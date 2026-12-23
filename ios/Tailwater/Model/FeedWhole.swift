import Foundation

/// Whether a downloaded file may replace the saved copy: a port of `whole` in docs/app/js/check.js. This looks at the file as
/// it arrived, before FeedCheck cleans it for display: a damaged file can often still be shown, but it is never good enough to
/// save. Every part backend/collect.py always writes must be there and sound. A reading may be null, because that is how the
/// collector says "unknown". One that is missing, negative or not a number is damage.
enum FeedWhole {
    private typealias JSON = FeedCheck.JSON
    private typealias Object = [String: FeedCheck.JSON]

    /// `path` is the file's name in the feed ("norfork.json", "gauges/07359002.json").
    static func check(_ path: String, _ data: Data) -> Bool {
        guard let f = (try? JSONDecoder().decode(JSON.self, from: data))?.object, !f.isEmpty else { return false }
        let id = String((path.split(separator: "/").last ?? "").dropLast(".json".count))
        if path == "index.json" { return index(f) }
        if FeedCheck.identity[id] != nil, path == id + ".json" { return river(f, id) }
        if path.hasPrefix("gauges/") { return gauge(f, id) }
        if path == id + ".json", id.hasSuffix("_history") { return history(f, String(id.dropLast("_history".count))) }
        // The other files hold no readings: not empty, and for the river or gauge in their name if they name one.
        guard path.contains("/") else { return true }
        let own = [f["id"], f["river"], f["dam_id"], f["site"], f["dam"]?.object?["id"], f["water"]?.object?["id"]].compactMap { $0?.string }
        return own.isEmpty || own.contains(id)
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
        guard f["site"]?.string == id, let made = f["generated_at"], time(made), let lists = f["series"]?.object?.values, !lists.isEmpty else { return false }
        return lists.allSatisfy { l in l.array.map { !$0.isEmpty && $0.allSatisfy { p in p.array.map { $0.count >= 2 && $0.allSatisfy(number) } ?? false } } ?? false }
    }

    /// Daily lake level and generation, [[date, lake, MWh]].
    private static func history(_ f: Object, _ id: String) -> Bool {
        guard f["dam"]?.string == id, let rows = f["rows"]?.array, !rows.isEmpty else { return false }
        return rows.allSatisfy { r in r.array.map { $0.count == 3 && $0[0].string != nil && $0.dropFirst().allSatisfy { $0.isNull || number($0) } } ?? false }
    }

    private static func index(_ f: Object) -> Bool {
        let ids = (f["dams"]?.array ?? []).compactMap { $0.object?["id"]?.string }
        return absentOr(f["generated_at"], time) && f["generated_at"]?.string != nil && every(f["dams"]) { text($0["id"]) && text($0["name"]) && text($0["river"]) } &&
            Set(ids).isSuperset(of: FeedCheck.identity.keys)
    }

    private static let columns = ["hour_start", "gen_mwh", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft"]

    /// The lists of days and hours may be empty, because the collector writes that when a source gives it nothing, but every
    /// entry in them has to be sound.
    private static func river(_ f: Object, _ id: String) -> Bool {
        guard FeedCheck.check(.object(f), id: id) != nil, let dam = f["dam"]?.object, let now = f["current"]?.object,
              let hourly = f["hourly"]?.object, let rows = hourly["rows"]?.array, let made = f["generated_at"], time(made) else { return false }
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
        return written(f, ["regulations", "research", "fly_report", "river_report"]) { $0.object != nil } && f["flies"]?.array != nil && written(f, ["rain_forecast"]) { $0.array != nil }
    }
}
