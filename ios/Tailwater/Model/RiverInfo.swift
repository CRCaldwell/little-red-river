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
}

struct RegSection: Codable, Hashable, Identifiable {
    var id: String { (name ?? "") + (area ?? "") }
    let name: String?
    let area: String?
    let youth: Bool?
    let rules: [String]?
    let notes: String?
}

struct Research: Codable {
    let updated: String?
    let nextReview: String?
    let surveys: [Survey]?
    let studies: [Study]?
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
        let n = v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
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
