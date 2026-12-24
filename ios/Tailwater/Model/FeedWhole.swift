import Foundation

/// Whether a downloaded file may replace the saved copy: a port of `whole` in docs/app/js/check.js. This looks at the file as
/// it arrived, before FeedCheck cleans it for display: a damaged file can often still be shown, but it is never good enough to
/// save. Every part backend/collect.py always writes must be there and sound. A reading may be null, because that is how the
/// collector says "unknown". One that is missing, negative or not a number is damage. Every kind of file must also say when it was
/// published, or nothing could tell an old copy from a new one, and hold as many parts as were written.
enum FeedWhole {
    private typealias JSON = FeedCheck.JSON
    private typealias Object = [String: FeedCheck.JSON]

    /// `path` is the file's name in the feed ("norfork.json", "gauges/07359002.json").
    static func check(_ path: String, _ data: Data) -> Bool {
        guard let f = (try? JSONDecoder().decode(JSON.self, from: data))?.object, f["generated_at"].map(time) ?? false else { return false }
        return sealed(f) && (f["river"] != nil || !path.hasPrefix("weather/")) && complete(path, f)
    }

    /// How many named values and list entries `v` holds at every depth. backend/seal.py writes this number as `parts`.
    private static func size(_ v: JSON) -> Int {
        switch v {
        case .object(let o): return o.reduce(0) { n, e in e.key == "parts" ? n : n + 1 + size(e.value) }
        case .array(let l): return l.reduce(0) { $0 + 1 + size($1) }
        default: return 0
        }
    }
    /// Whether nothing was lost: a file, or its fishing rules, holds exactly as many parts as it says.
    static func sealed(_ o: [String: FeedCheck.JSON]) -> Bool { o["parts"]?.number == Double(size(.object(o))) }

    /// Every part is there and sound. A copy saved by an earlier version of the app can be complete and still have no time and no
    /// number of parts.
    static func complete(_ path: String, _ data: Data) -> Bool {
        (try? JSONDecoder().decode(JSON.self, from: data))?.object.map { complete(path, $0) } ?? false
    }

    private static func complete(_ path: String, _ f: Object) -> Bool {
        if f["parts"] != nil, !sealed(f) { return false }
        let id = String((path.split(separator: "/").last ?? "").dropLast(".json".count))
        if path == "index.json" { return index(f) }
        if FeedCheck.identity[id] != nil, path == id + ".json" { return river(f, id) }
        if path.hasPrefix("gauges/") { return gauge(f, id) }
        if path == id + ".json", id.hasSuffix("_history") { return history(f, String(id.dropLast("_history".count))) }
        if path == "swpa.json" { return pages(f["pages"]) }
        guard path.split(separator: "/").count == 2 else { return false }
        return other(String(path.prefix { $0 != "/" }), f, id)
    }

    /// Whether a whole file should take the place of the good copy `saved`: not when it was made earlier, as when a server in
    /// between hands out an old copy, and not when it doesn't say when it was made. A saved copy without a time comes from an
    /// earlier version of the app; a saved time in the future comes from a wrong clock. Neither holds anything back.
    static func replaces(_ data: Data, _ saved: Data?, now: Date = Dates.now()) -> Bool {
        notOlder(made(data), saved.flatMap(made), now: now)
    }

    /// The same for a screen that has nothing whole to show: a damaged file may still take the place of a damaged one that is `shown`,
    /// but never of one that was made later, and never without saying when it was made.
    static func notOlder(_ new: Date?, _ shown: Date?, now: Date = Dates.now()) -> Bool {
        guard let new else { return false }
        return shown.map { new >= $0 || $0 > now.addingTimeInterval(5 * 60) } ?? true
    }

    static func made(_ data: Data) -> Date? {
        struct Made: Decodable { let generated_at: String? }
        return (try? JSONDecoder().decode(Made.self, from: data))?.generated_at.flatMap(Dates.time)
    }

    private static let turn = NSLock()

    /// The one way to save a file of the feed. Answers can arrive several at once and in any order, so the file is compared with the
    /// copy that is saved at that moment, and written, in one step. Returns the copy to use: the new one, or the saved one when that
    /// is newer. Nil when the new one is not whole, and then nothing is saved.
    static func save(_ path: String, _ data: Data, to file: URL) -> Data? {
        guard check(path, data) else { return nil }
        turn.lock()
        defer { turn.unlock() }
        if let saved = try? Data(contentsOf: file), !replaces(data, saved), complete(path, saved) { return saved }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }

    /// Whether a file is for the river or gauge in its name. One that isn't, or that isn't an object, is no answer at all.
    static func ours(_ path: String, _ data: Data) -> Bool {
        guard let f = (try? JSONDecoder().decode(JSON.self, from: data))?.object else { return false }
        let parts = path.split(separator: "/").map(String.init), id = String((parts.last ?? "").dropLast(".json".count)), of = (f["dam"]?.object ?? f["water"]?.object)?["id"]?.string
        guard parts.count > 1 else {
            return FeedCheck.identity[id] != nil ? of == id : id.hasSuffix("_history") ? f["dam"]?.string == String(id.dropLast("_history".count)) : true
        }
        switch parts[0] {
        case "maps": return f["id"]?.string == id
        case "gauges": return f["site"]?.string == id
        case "fishing": return of == id
        case "guides": return f["dam_id"]?.string == id
        case "local", "hatches", "water_temp": return f["river"]?.string == id
        case "weather": return f["river"] == nil || f["river"]?.string == id // older weather files don't name it
        default: return true
        }
    }

    /// The files without river readings: for the river in their name, and with the parts their screen needs. A kind this doesn't
    /// know is never saved unchecked.
    private static func other(_ kind: String, _ f: Object, _ id: String) -> Bool {
        switch kind {
        case "maps":
            func box(_ v: JSON?) -> Bool { v?.array.map { $0.count == 4 && $0.allSatisfy(number) } ?? false }
            func lines(_ v: JSON?) -> Bool { v?.array?.allSatisfy { $0.array?.allSatisfy(pair) ?? false } ?? false }
            guard f["id"]?.string == id, text(f["river"]), pair(f["dam"]), box(f["bbox"]), box(f["mapBbox"]), lines(f["lake"]), lines(f["lakeOutline"]),
                  let line = f["riverLine"]?.array, line.count > 10, line.allSatisfy(pair) else { return false }
            return some(f["points"]) { text($0["name"]) && pair($0["coord"]) } && absentOr(f["gauges"]) { every($0) { text($0["usgs"]) } } &&
                // The closed water and special-regulation areas are part of the map: one that lost them would show closed water as
                // open. Every dam has both (the 100 yards below it are always closed); a river without any says so with an empty list.
                ["areas", "closures"].allSatisfy { k in every(f[k], area) && (f[k]?.array?.isEmpty == false || FeedCheck.identity[id] == nil) }
        case "weather":
            func period(_ p: Object) -> Bool { p["startTime"].map(time) ?? false && written(p, ["temperature"], number) && p["shortForecast"]?.string != nil }
            return (f["river"] == nil || f["river"]?.string == id) && written(f, ["station"]) { $0.object != nil } && some(f["hourly"], period) && some(f["daily"], period) &&
                written(f, ["observation"]) { o in o.object.map { absentOr($0["temperature"]) { t in t.object.map { written($0, ["value"], number) } ?? false } } ?? false }
        case "water_temp":
            // Normal water temperature: one entry for each day of the year, or null for a gauge without enough years.
            func normals(_ v: JSON) -> Bool { v.array.map { $0.count >= 365 && $0.allSatisfy { d in d.isNull || (d.array.map { $0.count >= 3 && $0.allSatisfy(number) } ?? false) } } ?? false }
            return f["river"]?.string == id && some(f["sites"]) { text($0["usgs"]) && text($0["name"]) && written($0, ["normal_by_doy"], normals) }
        case "fishing": return (f["dam"] ?? f["water"])?.object?["id"]?.string == id && f["regulations"].map(rules) ?? false
        case "local": return f["river"]?.string == id && text(f["emergency"]?.object?["call_first"]) && texts(f["safety"]?.object?["tips"])
        case "hatches": return f["river"]?.string == id && some(f["hatches"]) { text($0["name"]) && $0["months"]?.array?.allSatisfy(number) ?? false }
        case "guides": return f["dam_id"]?.string == id && some(f["entries"]) { text($0["name"]) }
        default: return false
        }
    }
    private static func pair(_ v: JSON?) -> Bool { v?.array.map { $0.count >= 2 && $0.allSatisfy(number) } ?? false }
    private static func some(_ v: JSON?, _ ok: (Object) -> Bool) -> Bool { every(v, ok) && v?.array?.isEmpty == false }
    /// SWPA's schedule: for each day, 24 hours for each project.
    /// Our four dams on SWPA's page. The others include a pump-back dam, which can be below 0.
    private static let ours: Set = ["GFD", "BSD", "NFD", "BEV"]
    private static func pages(_ v: JSON?) -> Bool {
        guard let days = v?.object, !days.isEmpty else { return false }
        return days.allSatisfy { day, page in FeedCheck.hasDay(["date": .string(day)]) && (page.object.map { !$0.isEmpty && $0.allSatisfy { code, h in hours(h, ours.contains(code) ? atLeast0 : number) } } ?? false) }
    }
    /// A river's fishing rules: all that was written, with a summary, and sections that each have a name and at least one rule.
    private static func rules(_ v: JSON) -> Bool { v.object.map { sealed($0) && text($0["summary"]) && some($0["sections"]) { text($0["name"]) && texts($0["rules"]) } } ?? false }
    private static func texts(_ v: JSON?) -> Bool { v?.array.map { !$0.isEmpty && $0.allSatisfy(text) } ?? false }
    /// A stretch of river with its own rule: what it is, where it runs, its line on the map, and its dates if it has any.
    private static func area(_ a: Object) -> Bool {
        text(a["name"]) && text(a["kind"]) && a["fromMile"]?.number != nil && a["toMile"]?.number != nil &&
            (a["line"]?.array.map { $0.count > 1 && $0.allSatisfy(pair) } ?? false) &&
            absentOr(a["season"]) { s in s.array.map { $0.count == 2 && $0.allSatisfy { $0.string?.range(of: #"^\d\d-\d\d$"#, options: .regularExpression) != nil } } ?? false }
    }

    private static func text(_ v: JSON?) -> Bool { !(v?.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    private static func time(_ v: JSON) -> Bool { v.string.flatMap(Dates.time) != nil }
    private static func number(_ v: JSON) -> Bool { v.number != nil }
    private static func atLeast0(_ v: JSON) -> Bool { (v.number ?? -1) >= 0 }
    private static func above0(_ v: JSON?) -> Bool { (v?.number ?? 0) > 0 }
    private static func chance(_ v: JSON) -> Bool { (0...1).contains(v.number ?? -1) }
    /// Written, and either null or accepted by `ok`. A key that isn't there is not the same as null.
    private static func written(_ f: Object, _ keys: [String], _ ok: (JSON) -> Bool) -> Bool { keys.allSatisfy { k in f[k].map { $0.isNull || ok($0) } ?? false } }
    /// As `written`, for the few fields that a feed from before R1 doesn't have.
    private static func absentOr(_ v: JSON?, _ ok: (JSON) -> Bool) -> Bool { v.map { $0.isNull || ok($0) } ?? true }
    private static func every(_ v: JSON?, _ ok: (Object) -> Bool) -> Bool { v?.array?.allSatisfy { $0.object.map(ok) ?? false } ?? false }
    private static func hours(_ v: JSON?, _ ok: (JSON) -> Bool) -> Bool { v?.array.map { $0.count == 24 && $0.allSatisfy { $0.isNull || ok($0) } } ?? false }

    /// USGS readings: every list is [[time, value]], and a list that the gauge has nothing for is left out.
    private static func gauge(_ f: Object, _ id: String) -> Bool {
        guard f["site"]?.string == id, let lists = f["series"]?.object?.values, !lists.isEmpty else { return false }
        return lists.allSatisfy { l in l.array.map { !$0.isEmpty && $0.allSatisfy { p in p.array.map { $0.count >= 2 && $0.allSatisfy(number) } ?? false } } ?? false }
    }

    /// Daily lake level and generation, [[date, lake, MWh]].
    private static func history(_ f: Object, _ id: String) -> Bool {
        guard f["dam"]?.string == id, let rows = f["rows"]?.array, !rows.isEmpty else { return false }
        return rows.allSatisfy { r in r.array.map { $0.count == 3 && FeedCheck.hasDay(["date": $0[0]]) && $0.dropFirst().allSatisfy { $0.isNull || number($0) } } ?? false }
    }

    private static func index(_ f: Object) -> Bool {
        let ids = (f["dams"]?.array ?? []).compactMap { $0.object?["id"]?.string }
        return every(f["dams"]) { text($0["id"]) && text($0["name"]) && text($0["river"]) } &&
            Set(ids).isSuperset(of: FeedCheck.identity.keys)
    }

    private static let columns = ["hour_start", "gen_mwh", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft"]

    /// The lists of days and hours may be empty, because the collector writes that when a source gives it nothing, but every
    /// entry in them has to be sound.
    private static func river(_ f: Object, _ id: String) -> Bool {
        guard FeedCheck.check(.object(f), id: id) != nil, let dam = f["dam"]?.object, let now = f["current"]?.object,
              let hourly = f["hourly"]?.object, let rows = hourly["rows"]?.array else { return false }
        guard text(dam["name"]), text(dam["river"]), above0(dam["units"]), above0(dam["unit_mw"]), above0(dam["unit_cfs"]) else { return false }
        guard written(now, ["hour_start", "lake_at"], time), written(now, ["lake_vs_top_conservation_ft"], number),
              written(now, ["gen_mwh", "units_equiv", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft"], atLeast0),
              absentOr(now["release_source"], { ["reported", "calculated"].contains($0.string) }) else { return false }
        guard every(f["schedule"], { d in FeedCheck.hasDay(d) && hours(d["scheduled_mw"], atLeast0) && hours(d["actual_mwh"], number) && absentOr(d["fetched_at"], time) && absentOr(d["checked_at"], time) }),
              every(f["forecast"], { d in FeedCheck.hasDay(d) && written(d, ["p_generate"], chance) && hours(d["hourly_p"], chance) && (d["likely_units"].map { hours($0, atLeast0) } ?? true) }) else { return false }
        // One odd value from the Corps would stay in the history for 30 days, so a negative one here is shown as unknown and
        // does not stop every update until it is gone.
        guard hourly["columns"]?.array?.map({ $0.string }) == columns,
              rows.allSatisfy({ r in r.array.map { $0.count == columns.count && time($0[0]) && $0.dropFirst().allSatisfy { $0.isNull || number($0) } } ?? false }) else { return false }
        return written(f, ["regulations"], rules) && written(f, ["research", "fly_report", "river_report"]) { $0.object != nil } && f["flies"]?.array != nil && written(f, ["rain_forecast"]) { $0.array != nil }
    }
}

/// The newest answer to each question a screen asks again and again, for the few minutes before it is worth asking again. Several
/// can arrive at once and in any order, and one that was made earlier than the answer held here never takes its place.
final class NewestAnswer<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [String: (made: Date?, at: Date, value: Value)] = [:]

    /// The answer that arrived in the last `seconds`, if any.
    func recent(_ key: String, _ seconds: Double) -> Value? {
        lock.withLock { held[key].flatMap { (0..<seconds).contains(Dates.now().timeIntervalSince($0.at)) ? $0.value : nil } }
    }

    /// Returns the answer to use: this one, or the one held here when that was made later (but not in the future) or when this one
    /// doesn't say when it was made. `save` runs only for an answer that is kept, before any other can be.
    func keep(_ key: String, _ value: Value, made: Date?, save: () -> Void = {}) -> Value {
        lock.withLock {
            if let h = held[key], !FeedWhole.notOlder(made, h.made) { return h.value }
            held[key] = (made, Dates.now(), value)
            save()
            return value
        }
    }

    /// For an answer that may be incomplete: `join` makes the one to use from it and the one held here, and nil refuses it. What is
    /// kept counts as made when the older of the two was, so that the next complete answer replaces it.
    func join(_ key: String, _ value: Value, made: Date, _ join: (_ held: Value?, _ new: Value) -> Value?) -> Value? {
        lock.withLock {
            let h = held[key]
            guard let joined = join(h?.value, value) else { return nil }
            held[key] = (h == nil ? made : [h?.made, made].compactMap { $0 }.min(), Dates.now(), joined)
            return joined
        }
    }
}
