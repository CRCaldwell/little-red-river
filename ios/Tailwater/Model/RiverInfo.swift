import Foundation

// Mirrors `regulations` and `research` in docs/data/<dam>.json.
// Regulations are refreshed from AGFC about every six months; research every few months.
// Every field is optional so partial or older feeds still decode.

struct Regulations: Codable {
    let updated: String?
    let nextReview: String?
    let sourceUrl: String?
    let summary: String?
    let sections: [RegSection]?
    let disclaimer: String?
    let otherSources: [LinkRef]?
}

struct LinkRef: Codable, Hashable {
    let title: String
    let url: String?
}

/// docs/data/fishing/<dam>.json: regulations + research for every river, including ones without a live feed.
struct FishingInfo: Codable {
    let dam: DamSummary
    let regulations: Regulations?
    let research: Research?
}

enum Rivers {
    /// Rivers with fishing/<id>.json files, in display order.
    static let fishingIds = ["greers_ferry", "bull_shoals", "norfork", "beaver"]
}

struct RegSection: Codable, Hashable, Identifiable {
    var id: String { (name ?? "") + (area ?? "") }
    let name: String?
    let area: String?
    let youth: Bool?
    /// Who may fish a youth area, e.g. "Under 16 (age 15 and younger). No minimum age."
    let age: String?
    let rules: [String]?
    let notes: String?
}

struct Research: Codable {
    let updated: String?
    let nextReview: String?
    let surveys: [Survey]?
    let studies: [Study]?
    let disclaimer: String?
}

struct Survey: Codable, Hashable, Identifiable {
    var id: String { (title ?? "") + (date ?? "") }
    let title: String?
    let org: String?
    let date: String?
    let location: String?
    let method: String?
    let url: String?
    let summary: String?
    let counts: [SurveyCount]?
}

struct SurveyCount: Codable, Hashable {
    let species: String
    let value: Double?
    let unit: String?
    let note: String?

    var valueLabel: String {
        guard let v = value else { return "" }
        let n = v == v.rounded() ? Int(v).formatted() : v.formatted(.number.precision(.fractionLength(1)))
        return unit.map { "\(n) \($0)" } ?? n
    }
}

struct Study: Codable, Hashable, Identifiable {
    var id: String { (title ?? "") + (date ?? "") }
    let title: String?
    let org: String?
    let date: String?
    let url: String?
    let summary: String?
    let findings: [String]?
}
