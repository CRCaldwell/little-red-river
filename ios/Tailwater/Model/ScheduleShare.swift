import Foundation

/// Plain-text summary of one day's SWPA schedule for the share sheet, e.g.
/// "Greers Ferry (Little Red River), Saturday, December 13: generating 2pm–6pm, up to 2 units (192 MWh scheduled)."
enum ScheduleShare {
    /// Where shared messages point. One place to change when the website moves to arkansastailwaters.com.
    static let siteURL = URL(string: "https://data.arkansastailwaters.com/")!

    /// `mw[h]` is the scheduled MWh for the hour starting at h (0-23), as the Schedule table shows it.
    static func text(damName: String, river: String, longDate: String, mw: [Int], unitMw: Double) -> String {
        let head = "\(damName) (\(river)), \(longDate):"
        var blocks: [(Int, Int)] = []
        var start: Int?
        for h in 0...mw.count {
            let on = h < mw.count && mw[h] > 0
            if on, start == nil { start = h }
            if !on, let s = start { blocks.append((s, h)); start = nil }
        }
        guard !blocks.isEmpty else {
            return "\(head) no generation scheduled.\nLive schedule: \(siteURL.absoluteString)"
        }
        let spans = blocks.map { "\(Dates.hourLabel($0.0))–\(Dates.hourLabel($0.1 % 24))" }.joined(separator: ", ")
        let peak = mw.max() ?? 0
        let units = unitMw > 0 ? max(1, Int((Double(peak) / unitMw).rounded())) : 0
        let unitText = units > 0 ? ", up to \(units) unit\(units == 1 ? "" : "s")" : ""
        return "\(head) generating \(spans)\(unitText) (\(mw.reduce(0, +)) MWh scheduled). Schedules can change without notice.\nLive schedule: \(siteURL.absoluteString)"
    }
}
