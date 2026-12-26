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

    /// The Corps' own readings, asked for only when the feed's are missing or stale, and no more often than `asks` allows. Nil when
    /// they aren't needed, can't be had or are no newer. When our feed was made just now and its reading is old all the same, the Corps
    /// itself is most likely late, and asking it once an hour is enough.
    static func fresher(than feed: DamFeed, asks: DirectAsk = DirectAsk()) async -> Current? {
        let now = Dates.now(), feedHour = feed.reading == .unknown ? nil : feed.current.hourStart.flatMap(Dates.time)
        guard now.timeIntervalSince(feedHour ?? .distantPast) > staleAfter else { return nil }
        let madeNow = feed.generatedAt.flatMap(Dates.time).map { now.timeIntervalSince($0) < 45 * 60 } ?? false
        return await asks.ask("corps \(feed.dam.id)", wait: madeNow ? DirectAsk.longest : DirectAsk.first) {
            let live = try await current(for: feed.dam)
            guard live.genMwh != nil, let hour = live.hourStart.flatMap(Dates.time), hour > (feedHour ?? .distantPast) else { return nil }
            return live
        }
    }

    /// Use the live block only if it says whether the dam is generating and is newer than what the feed can tell us.
    /// Its total release may still be unknown: the screens then say so, instead of showing an old total as current. Each level is
    /// the one measured last, wherever it came from.
    static func merged(_ feed: DamFeed, live: Current) -> DamFeed {
        let feedHour = feed.reading == .unknown ? nil : feed.current.hourStart.flatMap(Dates.time)
        guard let lh = live.hourStart.flatMap(Dates.time), lh > (feedHour ?? .distantPast),
              live.genMwh != nil else { return feed }
        var f = feed
        f.current = live
        func at(_ s: String?) -> Date { s.flatMap(Dates.time) ?? .distantPast }
        let c = feed.current
        if at(c.lakeAt) > at(live.lakeAt) { f.current.lastLake = c.lastLake; f.current.lakeAt = c.lakeAt; f.current.lastLakeVsFull = c.lastLakeVsFull }
        if at(c.tailwaterAt) > at(live.tailwaterAt) { f.current.lastTailwater = c.lastTailwater; f.current.tailwaterAt = c.tailwaterAt }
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
        guard gEnd != nil || lakeAt != nil else { return nil }
        // Generation often posts before the release (Res Out) for the same hour: fall back to plant + spill, but only
        // when both are posted. A missing spillway figure is not zero.
        let turbine = gEnd.flatMap { pl[$0] }, spill = gEnd.flatMap { sp[$0] }
        let release = FeedCheck.totalRelease(gEnd.flatMap { o[$0] }, turbine: turbine, spill: spill)
        let genMwh = gEnd.flatMap { g[$0] }
        let lake = lakeAt.flatMap { e[$0] }
        // Each level keeps the time it was measured, and DamFeed.levels() judges its age.
        let tailwaterAt = t.keys.max()
        return Current(
            hourStart: gEnd.map { Dates.iso.string(from: $0.addingTimeInterval(-3600)) },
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
            guard row.count >= 2, let ms = row[0], let v = row[1], v >= 0, ms / 1000 <= end.timeIntervalSince1970 else { continue }
            out[Date(timeIntervalSince1970: ms / 1000)] = v
        }
        return out
    }
}
