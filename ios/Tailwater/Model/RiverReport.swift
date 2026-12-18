import Foundation

// Mirrors `river_report` in docs/data/<dam>.json: summaries of published guide/agency reports,
// each linking back to the original. Every field is optional.

struct RiverReport: Codable {
    let checkedAt: String?
    let items: [RiverReportItem]?
}

struct RiverReportItem: Codable, Identifiable {
    var id: String { (source ?? "") + (url ?? "") }
    let source: String?
    let url: String?
    // Orvis shape
    let reporter: String?
    let reporterUrl: String?
    let date: String?
    let flies: [ReportFly]?
    // AGFC shape
    let entries: [ReportEntry]?
    let regulationNote: String?
    // Flys & Guides shape
    let posts: [ReportPost]?
    // Rouse Fly Fishing shape (also has reporter, date and entries)
    let author: String?
    let title: String?
    let conditions: [ReportCondition]?

    /// Newest date in this item (Orvis date or latest AGFC entry), yyyy-MM-dd.
    var latestDate: String? { ([date] + (entries ?? []).map(\.date)).compactMap { $0 }.max() }
}

struct ReportFly: Codable, Hashable {
    let name: String
    let color: String?
    let size: String?

    var label: String {
        var s = name
        if let c = color, !c.isEmpty, c != "variety" { s += " (\(c))" }
        if let z = size, !z.isEmpty { s += " #\(z)" }
        return s
    }
}

struct ReportEntry: Codable, Hashable {
    let reporter: String?
    let date: String?
    let fliesAndLures: [String]?
    let generationMentioned: Bool?
}

/// One short labelled fact from a guide's report, e.g. "Flow: Low", "Water temp: 55 degrees F".
struct ReportCondition: Codable, Hashable {
    let label: String
    let value: String
}

struct ReportPost: Codable, Hashable {
    let title: String
    let url: String?
}

extension RiverReport {
    /// The item with the most recent dated report, for one-line summaries (Apple TV).
    var newest: RiverReportItem? { items?.filter { $0.latestDate != nil }.max { ($0.latestDate ?? "") < ($1.latestDate ?? "") } }
}
