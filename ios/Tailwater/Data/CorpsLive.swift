import Foundation

/// Backup path for the readings that matter most (generation, release, lake, tailwater): if our feed falls
/// more than `staleAfter` behind, read them straight from the Corps' public CWMS Data API, the same source the
/// collector uses. So "is it generating right now?" keeps working even if our server stops updating.
/// Mirrors backend/cwms.py SERIES and the `current` block in backend/collect.py.
enum CorpsLive {
    /// The feed's newest hour normally runs 1.5–2.5 h behind (the Corps stamps hourly values at the end of the
    /// hour and posts them late). Counted from the start of the hour, so this is the moment the screens say "Data delayed".
    static let staleAfter = TimeInterval((FeedCheck.lateMinutes + 60) * 60)

    /// cwms_prefix from backend/dams.json. Kept here so the fallback works even when the feed can't be reached.
    static let prefix = [
        "greers_ferry": "GreersFerry_Dam",
        "bull_shoals": "Bull_Shoals_Dam",
        "norfork": "Norfork_Dam",
        "beaver": "Beaver_Dam",
    ]

    /// The parts of a reading that the Corps measures separately, each with a time of its own.
    private enum Part: CaseIterable { case generation, lake, tailwater }

    /// When a part was measured, or nil when it isn't known. Generation counts from the start of its hour.
    private static func at(_ p: Part, _ c: Current) -> Date? {
        switch p {
        case .generation: c.genMwh == nil ? nil : c.hourStart.flatMap(Dates.time)
        case .lake: c.lastLake == nil ? nil : c.lakeAt.flatMap(Dates.time)
        case .tailwater: c.lastTailwater == nil ? nil : c.tailwaterAt.flatMap(Dates.time)
        }
    }

    /// The same for what the feed can tell us.
    private static func at(_ p: Part, _ feed: DamFeed) -> Date? { p == .generation && feed.reading == .unknown ? nil : at(p, feed.current) }

    private static func newer(_ p: Part, _ live: Current, than feed: DamFeed) -> Bool {
        at(p, live).map { $0 > (at(p, feed) ?? .distantPast) } ?? false
    }

    /// The Corps' own readings, asked for only when the feed's generation, lake or tailwater is missing or stale, and no more often
    /// than `asks` allows. Nil when none is, or when the Corps has nothing newer for one that is. A feed made just now can have an old
    /// reading too: then either the Corps is late or our server could not reach it, so it is worth asking.
    static func fresher(than feed: DamFeed, asks: DirectAsk = DirectAsk()) async -> Current? {
        guard needed(feed) else { return nil }
        return await asks.ask("corps \(feed.dam.id)") {
            let live = try await current(for: feed.dam)
            return helps(live, feed) ? live : nil
        }
    }

    private static func stale(_ feed: DamFeed) -> [Part] {
        Part.allCases.filter { p in
            let limit = p == .generation ? staleAfter : TimeInterval(FeedCheck.lateMinutes * 60)
            return Dates.now().timeIntervalSince(at(p, feed) ?? .distantPast) > limit
        }
    }

    /// Whether the feed has nothing for a part, or only an old reading.
    static func needed(_ feed: DamFeed) -> Bool { !stale(feed).isEmpty }

    /// Whether the Corps' answer has something newer for such a part.
    static func helps(_ live: Current, _ feed: DamFeed) -> Bool { stale(feed).contains { newer($0, live, than: feed) } }

    /// The feed with every part that the Corps measured later: the generation with its flows, the lake and the tailwater, each by its
    /// own time. The total release may still be unknown: the screens then say so, instead of showing an old total as current.
    static func merged(_ feed: DamFeed, live: Current) -> DamFeed {
        var f = feed
        let c = feed.current
        if live.liveFromCorps == true, newer(.generation, live, than: feed) {
            f.current = live
            (f.current.lastLake, f.current.lakeAt, f.current.lastLakeVsFull) = (c.lastLake, c.lakeAt, c.lastLakeVsFull)
            (f.current.lastTailwater, f.current.tailwaterAt, f.current.levelsFromCorps) = (c.lastTailwater, c.tailwaterAt, c.levelsFromCorps)
        }
        if newer(.lake, live, than: feed) {
            (f.current.lastLake, f.current.lakeAt, f.current.lastLakeVsFull, f.current.levelsFromCorps) = (live.lastLake, live.lakeAt, live.lastLakeVsFull, true)
        }
        if newer(.tailwater, live, than: feed) {
            (f.current.lastTailwater, f.current.tailwaterAt, f.current.levelsFromCorps) = (live.lastTailwater, live.tailwaterAt, true)
        }
        return f
    }

    static func current(for dam: DamInfo) async throws -> Current {
        guard let p = prefix[dam.id] else { throw URLError(.unsupportedURL) }
        async let gen = series("\(p).Energy-Gen_Plant.Total.1Hour.1Hour.CCP-Comp")
        async let plant = series("\(p).Flow-Plant.Ave.1Hour.1Hour.CCP-Comp")
        async let spill = series("\(p).Flow-Tainter Total.Ave.1Hour.1Hour.Regi-Comp")
        async let out = series("\(p).Flow-Res Out.Ave.1Hour.1Hour.Regi-Comp")
        async let elev = series("\(p)-Headwater.Elev.Inst.1Hour.0.Decodes-rev")
        async let tw = series("\(p)-Tailwater.Elev-Downstream.Inst.1Hour.0.Decodes-rev")
        var failure: Error = URLError(.zeroByteResource)
        var g = [Date: Double]()
        do { g = try await gen } catch { failure = error }
        let pl = (try? await plant) ?? [:], sp = (try? await spill) ?? [:]
        let o = (try? await out) ?? [:], e = (try? await elev) ?? [:], t = (try? await tw) ?? [:]
        guard let c = build(dam: dam, gen: g, plant: pl, spill: sp, out: o, elev: e, tail: t) else {
            throw failure
        }
        return c
    }

    /// Turns the Corps series into a `current` block. Pure, so it can be tested.
    static func build(dam: DamInfo, gen g: [Date: Double], plant pl: [Date: Double], spill sp: [Date: Double],
                      out o: [Date: Double], elev e: [Date: Double], tail t: [Date: Double]) -> Current? {

        // Hourly generation and flows are stamped at the END of the hour; the feed labels the hour by its start.
        let gEnd = g.keys.max()
        let lakeAt = e.keys.max()
        let tailwaterAt = t.keys.max()
        guard gEnd != nil || lakeAt != nil || tailwaterAt != nil else { return nil }
        // Generation often posts before the release (Res Out) for the same hour: fall back to plant + spill, but only
        // when both are posted. A missing spillway figure is not zero.
        let turbine = gEnd.flatMap { pl[$0] }, spill = gEnd.flatMap { sp[$0] }
        let release = FeedCheck.totalRelease(gEnd.flatMap { o[$0] }, turbine: turbine, spill: spill)
        let genMwh = gEnd.flatMap { g[$0] }
        let lake = lakeAt.flatMap { e[$0] }
        // Each level keeps the time it was measured, and DamFeed.levels() judges its age.
        return Current(
            hourStart: gEnd.map { Dates.iso.string(from: $0.addingTimeInterval(-3600 * (1 + (dam.genLagHours ?? 0)))) },
            genMwh: genMwh,
            unitsEquiv: genMwh.flatMap { g in dam.unitMw.map { (g / $0 * 100).rounded() / 100 } },
            turbineCfs: turbine,
            spillCfs: spill,
            releaseCfs: release.cfs,
            releaseSource: release.source,
            lastLake: lake.map { ($0 * 100).rounded() / 100 },
            lakeAt: lakeAt.map { Dates.iso.string(from: $0) },
            lastTailwater: tailwaterAt.flatMap { t[$0] }.map { ($0 * 100).rounded() / 100 },
            tailwaterAt: tailwaterAt.map { Dates.iso.string(from: $0) },
            lastLakeVsFull: vsFullPool(lake, dam.topConservationFt),
            liveFromCorps: true)
    }

    private static func vsFullPool(_ lake: Double?, _ top: Double?) -> Double? {
        guard let lake, let top else { return nil }
        return ((lake - top) * 100).rounded() / 100
    }

    private struct Response: Decodable {
        let name: String?
        let values: [[Double?]]?
    }

    /// Last 12 hours of one series as [time: value], with nulls, impossible values and hours not over yet left out.
    static func series(_ name: String) async throws -> [Date: Double] {
        var c = URLComponents(string: "https://cwms-data.usace.army.mil/cwms-data/timeseries")!
        let end = Dates.now(), begin = end.addingTimeInterval(-12 * 3600)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        c.queryItems = [
            .init(name: "name", value: name), .init(name: "office", value: "SWL"), .init(name: "units", value: "EN"),
            .init(name: "begin", value: f.string(from: begin)), .init(name: "end", value: f.string(from: end)),
        ]
        var req = URLRequest(url: c.url!, timeoutInterval: 20)
        req.setValue("application/json;version=2", forHTTPHeaderField: "Accept")
        req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await Download.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        let answer = try JSONDecoder().decode(Response.self, from: data)
        guard answer.name?.caseInsensitiveCompare(name) == .orderedSame else { throw URLError(.cannotParseResponse) } // readings of something else
        var out = [Date: Double]()
        for row in answer.values ?? [] {
            guard row.count >= 2, let ms = row[0], let v = row[1], (0..<10_000_000).contains(v), ms / 1000 <= end.timeIntervalSince1970 else { continue }
            out[Date(timeIntervalSince1970: ms / 1000)] = v
        }
        return out
    }
}
