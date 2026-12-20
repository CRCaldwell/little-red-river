import Foundation

// Mirrors `river_report` in docs/data/<dam>.json: summaries of published guide/agency reports,
// each linking back to the original. Every field is optional.

struct RiverReport: Codable {
    let checkedAt: String?
    let items: [RiverReportItem]?
    /// The feed drops reports older than this many days and lists the rest newest first.
    let maxAgeDays: Int?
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

    /// Newest date in this item (its own date, latest AGFC entry or Flys & Guides post), yyyy-MM-dd.
    /// The feed also sends it as `latest_date`.
    let latestDateField: String?
    var latestDate: String? { ([latestDateField, date] + (entries ?? []).map(\.date) + (posts ?? []).map(\.date)).compactMap { $0 }.max() }

    enum CodingKeys: String, CodingKey {
        case source, url, reporter, reporterUrl, date, flies, entries, regulationNote, posts, author, title, conditions
        case latestDateField = "latestDate"
    }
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
    let date: String?
}

extension RiverReport {
    /// The item with the most recent dated report, for one-line summaries (Apple TV).
    var newest: RiverReportItem? { items?.filter { $0.latestDate != nil }.max { ($0.latestDate ?? "") < ($1.latestDate ?? "") } }
}
