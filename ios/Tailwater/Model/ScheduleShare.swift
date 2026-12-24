import Foundation

/// Plain-text summary of one day's SWPA schedule for the share sheet, e.g.
/// "Greers Ferry (Little Red River), Saturday, December 13: generating 2pm–6pm, up to 2 units (192 MWh scheduled)."
enum ScheduleShare {
    /// Where shared messages point. One place to change when the website moves to arkansastailwaters.com.
    static let siteURL = URL(string: "https://data.arkansastailwaters.com/")!

    /// `check` = when SWPA last confirmed it, for a day that isn't over.
    /// `mw[h]` is the scheduled MWh for the hour starting at h (0-23), as the Schedule table shows it; nil = not known.
    static func text(damName: String, river: String, longDate: String, mw: [Double?], unitMw: Double?, check: (old: Bool, text: String)? = nil) -> String {
        // An unverified schedule says so before it says anything else.
        let old = check?.old == true
        let head = "\(damName) (\(river)), \(longDate):" + (old ? " \(check!.text) It showed:" : ""), tail = "\nLive schedule: \(siteURL.absoluteString)"
        let seen = check.map { $0.old ? "" : " \($0.text)." } ?? ""
        let missing = mw.filter { $0 == nil }.count
        let gap = missing > 0 ? " \(missing) hour\(missing == 1 ? " is" : "s are") missing from this schedule." : ""
        let on = mw.indices.filter { h in (mw[h] ?? 0) > 0 }
        guard let peak = on.compactMap({ mw[$0] }).max() else {
            return "\(head) \(missing > 0 ? "schedule incomplete." : "no generation scheduled.")\(gap)\(seen) Schedules can change without notice.\(tail)"
        }
        // Under half a unit is still water, but calling it "1 unit" would overstate it.
        let units = unitMw.map { peak < $0 * FeedCheck.halfUnit ? ", low output (under half a unit)" : ", up to \(NextGen.units(max(1, Int((peak / $0).rounded()))))" } ?? ""
        let total = Dates.whole(mw.compactMap { $0 }.reduce(0, +))
        return "\(head) generating \(NextGen.stretches(on))\(units) (\(missing > 0 ? "at least " : "")\(total) MWh scheduled).\(gap)\(seen) Schedules can change without notice.\(tail)"
    }
}
