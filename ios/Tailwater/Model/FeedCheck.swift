import Foundation

/// The data check every feed goes through before any screen sees it: a port of docs/app/js/check.js, tested on the same
/// cases (TailwaterTests/Fixtures/parity_cases.json). Rule: a value that is missing, malformed or impossible becomes nil
/// ("unknown"). It never becomes zero, "off" or "calm".
enum FeedCheck {
    static let lateMinutes = 180            // a reading more than 3 hours old is "delayed" (owner's decision, 12/22/2026)
    static let halfUnit = 0.5
    enum Failure: Error { case wrongRiver }

    /// Any JSON value. Used to clean a file before it is decoded into the app's own types.
    enum JSON: Codable {
        case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else if let v = try? c.decode(String.self) { self = .string(v) }
            else if let v = try? c.decode([JSON].self) { self = .array(v) }
            else { self = .object(try c.decode([String: JSON].self)) }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .null: try c.encodeNil()
            case .bool(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .string(let v): try c.encode(v)
            case .array(let v): try c.encode(v)
            case .object(let v): try c.encode(v)
            }
        }

        init(_ v: Double?) { if let v { self = .number(v) } else { self = .null } }
        init(_ v: String?) { if let v { self = .string(v) } else { self = .null } }
        var number: Double? { if case .number(let v) = self, v.isFinite { return v }; return nil }
        var string: String? { if case .string(let v) = self { return v }; return nil }
        var array: [JSON]? { if case .array(let v) = self { return v }; return nil }
        var object: [String: JSON]? { if case .object(let v) = self { return v }; return nil }
        var isNull: Bool { if case .null = self { return true }; return false }
    }

    private static func atLeast0(_ v: JSON?) -> Double? { v?.number.flatMap { $0 >= 0 ? $0 : nil } }
    private static func above0(_ v: JSON?) -> Double? { v?.number.flatMap { $0 > 0 ? $0 : nil } }
    private static func chance(_ v: JSON?) -> Double? { v?.number.flatMap { (0...1).contains($0) ? $0 : nil } }
    static func hasDay(_ d: [String: JSON]) -> Bool {
        guard let s = d["date"]?.string, s.count == 10, let t = Dates.day.date(from: s) else { return false }
        return Dates.day.string(from: t) == s
    }

    /// Always 24 entries, one per clock hour. A list of any other length can't be matched to hours, so all are unknown.
    private static func hours24(_ v: JSON?, _ ok: (JSON?) -> Double?) -> [Double?] {
        guard let a = v?.array, a.count == 24 else { return Array(repeating: nil, count: 24) }
        return a.map { ok($0) }
    }
    private static func list(_ a: [Double?]) -> JSON { .array(a.map { JSON($0) }) }

    /// Total release for one hour. Same rule as backend/release.py: turbine + spillway when no total is posted (both must
    /// be known), and a posted total more than 10% (at least 50 cfs) below its known parts is not used.
    static func totalRelease(_ total: Double?, turbine: Double?, spill: Double?) -> (cfs: Double?, source: String?) {
        let parts = (turbine ?? 0) + (spill ?? 0)
        if let total, total >= parts - max(50, parts * 0.1) { return (total, "reported") }
        if let turbine, let spill { return ((turbine + spill).rounded(), "calculated") }
        return (nil, nil)
    }

    /// The Corps posts turbine flow before spillway flow, so a total that only repeats the turbine flow, with no
    /// spillway figure, is not proof of the total.
    private static func onlyTurbine(_ total: Double?, turbine: Double?, spill: Double?) -> Bool {
        guard let total, let turbine, spill == nil else { return false }
        return abs(total - turbine) <= 1
    }

    private static func current(_ raw: [String: JSON], unitMw: Double?, latest: Date) -> [String: JSON] {
        var gen = atLeast0(raw["gen_mwh"]), units = atLeast0(raw["units_equiv"])
        let turbine = atLeast0(raw["turbine_cfs"]), spill = atLeast0(raw["spill_cfs"])
        var release = atLeast0(raw["release_cfs"])
        var source = raw["release_source"]?.string
        if source != "reported" && source != "calculated" { source = nil }
        // A feed without `release_source` (before R1 Batch 2) counted a missing spillway as zero.
        if spill == nil, source == "calculated" || (source == nil && onlyTurbine(release, turbine: turbine, spill: spill)) { release = nil }
        let total = totalRelease(release, turbine: turbine, spill: spill)
        if total.source != "reported" { source = total.source } // a feed that doesn't say where its total came from stays unlabelled
        let start = raw["hour_start"]?.string.flatMap { s in Dates.time(s).flatMap { $0 <= latest ? s : nil } }
        // units_equiv is only MWh divided by one unit's size and rounded, so near zero it proves nothing without the MWh.
        let idle = units.map { $0 < 0.05 } ?? false
        if gen == nil && idle { units = nil }
        if gen == 0 && units != nil && !idle { gen = nil; units = nil } // the two disagree
        if let g = gen, units == nil, let u = unitMw { units = (g / u * 100).rounded() / 100 }
        return raw.merging([
            "hour_start": JSON(start), "gen_mwh": JSON(gen), "units_equiv": JSON(units), "turbine_cfs": JSON(turbine), "spill_cfs": JSON(spill),
            "release_cfs": JSON(total.cfs), "release_source": JSON(source), "lake_ft": JSON(above0(raw["lake_ft"])),
            "tailwater_ft": JSON(above0(raw["tailwater_ft"])), "lake_vs_top_conservation_ft": JSON(raw["lake_vs_top_conservation_ft"]?.number),
            "live_from_corps": .null,
        ]) { _, new in new }
    }

    /// When the lake and the tailwater level were measured, for DamFeed.levels() to judge. The history says when each was last there,
    /// and a time in the feed itself counts too: the older of the two is believed.
    private static func dateLevels(_ c: inout [String: JSON], _ rows: JSON, latest: Date) {
        for (key, column) in [("lake_at", 5), ("tailwater_at", 6)] {
            let row = rows.array?.last { $0.array?[column].number != nil }?.array?[0].string.flatMap(Dates.time)
            c[key] = JSON([row, c[key]?.string.flatMap(Dates.time)].compactMap { $0 }.filter { $0 <= latest }.min().map(Dates.iso.string(from:)))
        }
    }

    /// Hour-by-hour history with every missing hour put back as a row of nulls.
    private static func rows(_ raw: JSON?, latest: Date) -> JSON {
        var at: [Int: [Double?]] = [:]
        for r in raw?.array ?? [] {
            guard let r = r.array, let t = r.first?.string.flatMap(Dates.time), t <= latest else { continue }
            func cell(_ i: Int) -> JSON? { i < r.count ? r[i] : nil }
            let v = (1...4).map { atLeast0(cell($0)) } + (5...6).map { above0(cell($0)) }
            let hour = Int((t.timeIntervalSince1970 / 3600).rounded(.down))
            if let old = at[hour] { at[hour] = zip(v, old).map { $0 ?? $1 } } else { at[hour] = v }
        }
        // [generation, turbine, spillway, total, lake, tailwater]. An hour never says where its total came from, and two rows
        // for the same hour can each hold half of it, so this looks at the finished hour.
        for (h, v) in at where onlyTurbine(v[3], turbine: v[1], spill: v[2]) { at[h]![3] = nil }
        guard let newest = at.keys.max(), let oldest = at.keys.min() else { return .array([]) }
        return .array((max(oldest, newest - 45 * 24)...newest).map { h in
            .array([.string(Dates.iso.string(from: Date(timeIntervalSince1970: Double(h) * 3600)))] + (at[h] ?? Array(repeating: nil, count: 6)).map { JSON($0) })
        })
    }

    private static func objects(_ v: JSON?) -> [[String: JSON]] { (v?.array ?? []).compactMap(\.object) }

    /// A checked copy of one river's feed file, or nil when the file isn't for the river that was asked for.
    static func check(_ raw: JSON, id: String? = nil) -> [String: JSON]? {
        guard var f = raw.object, var dam = f["dam"]?.object else { return nil }
        if let id {
            if dam["id"]?.string != id { return nil }
            // The dam and river names must not contradict the ID. A feed that leaves one out is still accepted.
            for (key, want) in identity[id] ?? [:] {
                if let got = dam[key], !got.isNull, got.string != want { return nil }
                dam[key] = .string(want)
            }
        }
        // Nothing can be measured after the feed was made.
        let made = f["generated_at"]?.string.flatMap(Dates.time), latest = made?.addingTimeInterval(3600) ?? .distantFuture
        let unitMw = above0(dam["unit_mw"])
        for k in ["units", "unit_mw", "unit_cfs", "top_conservation_ft"] { dam[k] = JSON(above0(dam[k])) }
        // Anything but 1, 2 or 3 whole hours is a mistake in the feed.
        dam["gen_lag_hours"] = JSON(dam["gen_lag_hours"]?.number.flatMap { [1, 2, 3].contains($0) ? $0 : nil })
        f["generated_at"] = JSON(f["generated_at"]?.string)
        f["dam"] = .object(dam)
        let history = rows(f["hourly"]?.object?["rows"], latest: latest)
        var now = current(f["current"]?.object ?? [:], unitMw: unitMw, latest: latest)
        dateLevels(&now, history, latest: latest)
        f["current"] = .object(now)
        f["schedule"] = .array(objects(f["schedule"]).filter(hasDay).map { d in
            let mw = hours24(d["scheduled_mw"], atLeast0)
            // When SWPA's page was last read successfully. A feed from before R1 Batch 3 only says when this version was first
            // seen. A check that is later than the feed itself never happened, so an earlier one counts instead.
            let checked = ["checked_at", "fetched_at"].compactMap { d[$0]?.string.flatMap(Dates.time) }.filter { $0 <= made ?? Dates.now() }.max()
            return .object(d.merging(["checked": JSON(checked.map(Dates.iso.string(from:))), "scheduled_mw": list(mw), "actual_mwh": list(hours24(d["actual_mwh"], atLeast0))]) { _, new in new })
        })
        f["forecast"] = .array(objects(f["forecast"]).filter(hasDay).map { d in
            .object(d.merging(["p_generate": JSON(chance(d["p_generate"])), "hourly_p": list(hours24(d["hourly_p"], chance)),
                               "likely_units": list(hours24(d["likely_units"], atLeast0)), "expected_mwh": JSON(atLeast0(d["expected_mwh"])), "basis": JSON(d["basis"]?.string)]) { _, new in new })
        })
        f["rain_forecast"] = .array(objects(f["rain_forecast"]).filter { $0["rain_in"]?.number != nil && $0["pop"]?.number != nil }.map { .object($0) })
        f["hourly"] = .object(["rows": history])
        return f
    }

    private static let core: Set = ["generated_at", "dam", "current", "schedule", "forecast", "hourly", "regulations"]
    private static let dam: Set = ["id", "name", "river", "units", "unit_mw", "unit_cfs", "top_conservation_ft", "gen_lag_hours"]
    private static let day: Set = ["date", "scheduled_mw", "actual_mwh", "p_generate", "hourly_p", "likely_units", "expected_mwh", "checked", "basis"]
    /// As in backend/dams.json.
    static let identity = [
        "greers_ferry": ["name": "Greers Ferry", "river": "Little Red River"],
        "bull_shoals": ["name": "Bull Shoals", "river": "White River"],
        "norfork": ["name": "Norfork", "river": "North Fork River"],
        "beaver": ["name": "Beaver", "river": "White River (Beaver tailwater)"],
    ]

    /// One river's feed file, checked. Throws when it isn't JSON or isn't that river. Damage in an optional part (flies,
    /// the forecast's summary) drops the optional parts, never the readings.
    static func parse(_ data: Data, id: String? = nil) throws -> DamFeed {
        guard let f = check(try JSONDecoder().decode(JSON.self, from: data), id: id) else { throw Failure.wrongRiver }
        if let feed = try? decode(f) { return feed }
        var c = f.filter { core.contains($0.key) }
        c["dam"] = .object((f["dam"]?.object ?? [:]).filter { dam.contains($0.key) })
        for k in ["schedule", "forecast"] { c[k] = .array(objects(f[k]).map { .object($0.filter { day.contains($0.key) }) }) }
        if let feed = try? decode(c) { return feed }
        c["regulations"] = nil
        return try decode(c)
    }

    private static func decode(_ f: [String: JSON]) throws -> DamFeed {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(DamFeed.self, from: JSONEncoder().encode(JSON.object(f)))
    }
}

/// When a USGS gauge reading or a lake level was measured, and whether it is too old (or too far ahead) to stand for the water now.
struct GaugeSeen {
    let late: Bool, text: String

    init(_ t: Date, now: Date) {
        let age = now.timeIntervalSince(t)
        late = age > Double(FeedCheck.lateMinutes) * 60 || age < -5 * 60
        text = "\(late ? "Data delayed · measured" : "Measured") \(Dates.clock(t, now: now))"
    }

    private init(late: Bool, text: String) { (self.late, self.text) = (late, text) }

    /// For values shown together: one line when all were measured at the same time, else one for each, so that a fresh value never hides
    /// that another is old, nor the other way round (web: gaugesSeen).
    static func each(_ values: [(name: String, at: Date?)], now: Date) -> [GaugeSeen] {
        let all = values.compactMap { v in v.at.map { (name: v.name, seen: GaugeSeen($0, now: now)) } }
        if Set(all.map(\.seen.text)).count < 2 { return all.prefix(1).map(\.seen) }
        return all.map { GaugeSeen(late: $0.seen.late, text: "\($0.name): \($0.seen.text.prefix(1).lowercased())\($0.seen.text.dropFirst())") }
    }
}

/// How old a forecast is, by when its file was made. After 3 hours it is late and says so; after a day, or when nothing says how old
/// it is, it is gone: not shown any more.
struct ForecastAge {
    let gone: Bool, late: Bool, from: String?
    var note: String? { from.map { "Data delayed · forecast from \($0)" } }

    init(_ made: Date?, now: Date) {
        gone = made.map { now.timeIntervalSince($0) > 86_400 } ?? true
        late = made.map { GaugeSeen($0, now: now).late } ?? true
        from = late && !gone ? made.map { Dates.clock($0, now: now) } : nil
    }
}

extension DamFeed {
    func forecastAge(now: Date) -> ForecastAge { ForecastAge(generatedAt.flatMap(Dates.time), now: now) }
    /// Our generation forecast, as long as it may still be used.
    func outlook(now: Date) -> [ForecastDay] { forecastAge(now: now).gone ? [] : forecast }
    /// The days of our forecast, the Corps' or the rain forecast that are not over.
    func outlookDays(now: Date) -> [ForecastDay] { outlook(now: now).filter { $0.date >= Dates.day.string(from: now) } }
    func corpsDays(now: Date) -> [CorpsRelease] { forecastAge(now: now).gone ? [] : (usaceReleaseForecast ?? []).filter { $0.date >= Dates.day.string(from: now) } }
    func rain(_ date: String, now: Date) -> RainDay? { forecastAge(now: now).gone ? nil : rainForecast?.first { $0.date == date } }
}

/// One status for every screen, the Watch and the watch face. None of them means the river is safe.
enum GenStatus: String, CaseIterable {
    case on, low, release, due, ran, soon, off, delayed, unknown

    /// Nothing is known about the water now: the reading is missing or too old.
    var unsure: Bool { self == .unknown || self == .delayed }

    var label: String {
        switch self {
        case .on: return "Generating"
        case .low: return "Generating at low output"
        case .release, .off: return "No generation observed"
        case .due: return "Scheduled to be running now"
        case .ran: return "Scheduled since the last reading"
        case .soon: return "Generation later today"
        case .delayed: return "Data delayed"
        case .unknown: return "Generation status unknown"
        }
    }
    var short: String {
        switch self {
        case .on: return "Generating"
        case .low: return "Low output"
        case .release: return "Water released"
        case .off: return "None observed"
        case .due: return "Scheduled now"
        case .ran: return "May have run"
        case .soon: return "Later today"
        case .delayed, .unknown: return "Unknown or delayed"
        }
    }
}

/// When the newest generation reading was measured.
struct Observed: Equatable { let end: Date, minutes: Int, late: Bool }

/// One hour of a day. `units` is nil when unknown; `scheduled` = SWPA's schedule; `unknown` = nobody has told us;
/// `old` = that schedule was not rechecked in the last 3 hours; `chance` = only our forecast covers this hour, and it doesn't
/// expect a run (a forecast is never "off"); `low` = scheduled under half a unit.
struct HourCell: Equatable {
    var on = false, low = false
    var units: Int? = 0
    var mw: Double?, p: Double?
    var scheduled = false, old = false, unknown = false, chance = false
}

extension DamFeed {
    enum Reading { case running, zero, unknown }

    /// What the newest reading proves: running, a measured zero, or nothing.
    var reading: Reading {
        if current.hourStart == nil { return .unknown }
        if (current.genMwh ?? 0) > 0 || (current.unitsEquiv ?? 0) > 0 { return .running }
        return current.genMwh == 0 ? .zero : .unknown
    }

    /// Nil if there is no reading, or if it lies in this device's future (then the clock or the stamp is wrong and no
    /// age can be trusted).
    func observed(now: Date = Dates.now()) -> Observed? {
        guard reading != .unknown, let start = current.hourStart.flatMap(Dates.time) else { return nil }
        let end = start.addingTimeInterval(3600), age = now.timeIntervalSince(end)
        if age < -5 * 60 { return nil }
        return Observed(end: end, minutes: max(0, Int((age / 60).rounded(.down))), late: age > Double(FeedCheck.lateMinutes) * 60)
    }

    /// The newest hour with a believable total, for when the current hour has none yet.
    func lastRelease(now: Date = Dates.now()) -> (end: Date, cfs: Double, source: String?)? {
        for h in hours.reversed() {
            let end = h.start.addingTimeInterval(3600)
            if now.timeIntervalSince(end) > Double(FeedCheck.lateMinutes) * 60 { return nil }
            let total = FeedCheck.totalRelease(h.releaseCfs, turbine: h.turbineCfs, spill: h.spillCfs)
            if let cfs = total.cfs, end <= now { return (end, cfs, total.source) }
        }
        return nil
    }

    func genStatus(now: Date = Dates.now()) -> GenStatus {
        guard let o = observed(now: now) else { return .unknown }
        if o.late { return .delayed }
        if reading == .running { return (current.unitsEquiv ?? 1) < FeedCheck.halfUnit ? .low : .on }
        // A tenth of one unit: in the year to Dec 2026 the routine release with no generation never passed 207 cfs (Norfork).
        // It marks out a substantial release; staying under it does not make the river safe. Without a total, the known parts count.
        let flow = current.releaseCfs ?? ((current.turbineCfs ?? 0) + (current.spillCfs ?? 0))
        if flow > (dam.unitCfs ?? 3000) * 0.1 { return .release }
        let cells = dayHours(Dates.day.string(from: now), now: now), hour = Dates.hour(now)
        if cells[hour].on && cells[hour].scheduled { return .due }
        if !ranSince(now: now).isEmpty { return .ran }
        return cells[hour...].contains { $0.on } ? .soon : .off
    }

    /// The hours between the newest reading and this one that SWPA scheduled a run for. Nothing has been observed for them yet,
    /// so a zero from before them says nothing about the water now.
    func ranSince(now: Date) -> [HourCell] {
        guard let end = observed(now: now)?.end else { return [] }
        let thisHour = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600
        return stride(from: end.timeIntervalSince1970, to: thisHour, by: 3600).map {
            let t = Date(timeIntervalSince1970: $0)
            return dayHours(Dates.day.string(from: t), now: now)[Dates.hour(t)]
        }.filter { $0.on && $0.scheduled }
    }

    /// SWPA's hours always win. An hour missing from a posted schedule can still be "likely on" from our forecast, but a
    /// forecast of "off" does not fill the hole: that hour stays unknown.
    func dayHours(_ date: String, likelyAt threshold: Double = 0.5, now: Date = Dates.now()) -> [HourCell] {
        let s = schedule.first { $0.date == date }, fc = outlook(now: now).first { $0.date == date }
        let posted = s?.isPosted ?? false, old = posted && !(s?.isVerified(now: now) ?? false)
        return (0..<24).map { h in
            let lu = fc?.likelyUnits[h], p = fc?.hourlyP[h]
            if let mw = s?.scheduledMw[h] {
                // Without the size of one unit we can't tell a small run from a large one, so any output counts.
                let on = dam.unitMw.map { mw >= $0 * FeedCheck.halfUnit } ?? (mw > 0)
                let units = on ? dam.unitMw.map { max(1, Int((mw / $0).rounded())) } : 0
                return HourCell(on: on, low: mw > 0 && !on, units: units, mw: mw, p: p, scheduled: true, old: old)
            }
            let likely = lu.map { $0 > 0 } ?? (p.map { $0 >= threshold } ?? false)
            return HourCell(on: likely, units: likely ? lu.map { Int($0.rounded()) } : 0, p: p,
                            unknown: !likely && (posted || (lu == nil && p == nil)), chance: !likely && !posted && (lu != nil || p != nil))
        }
    }

    /// Longest daylight run (5am to 8pm) with nothing on a verified SWPA schedule, where our forecast agrees: first and last
    /// hour, or nil. A forecast alone never makes such a run.
    func calmHours(_ date: String, now: Date = Dates.now()) -> ClosedRange<Int>? {
        guard let fc = outlook(now: now).first(where: { $0.date == date }), fc.hourlyP.allSatisfy({ $0 != nil }) else { return nil } // a missing hour is not a calm hour
        var best: ClosedRange<Int>?, start: Int?
        for (h, c) in dayHours(date, now: now).enumerated() where (5...20).contains(h) {
            guard c.scheduled, !c.old, c.mw == 0, (c.p ?? 1) < 0.15, (fc.likelyUnits[h] ?? 0) <= 0 else { start = nil; continue }
            let s = start ?? h
            start = s
            if best == nil || h - s > best!.upperBound - best!.lowerBound { best = s...h }
        }
        return best.flatMap { $0.count >= 3 ? $0 : nil }
    }
}

extension ScheduleDay {
    /// Was this day's schedule read from SWPA in the last 3 hours? An older copy may have been changed since. A check that lies
    /// in this device's future proves nothing (5 minutes are allowed for a slow clock, as for readings).
    func isVerified(now: Date = Dates.now()) -> Bool {
        guard let at = checked.flatMap(Dates.time) else { return false }
        return (-5 * 60...Double(FeedCheck.lateMinutes) * 60).contains(now.timeIntervalSince(at))
    }
}
