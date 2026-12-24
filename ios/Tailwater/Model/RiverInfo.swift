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
    /// What the summary was checked against, e.g. "2026-27 Arkansas Fishing Guidebook (effective July 1, 2026)".
    let verifiedAgainst: String?
    /// True when every rule is AGFC's own wording, quoted word for word.
    let quoted: Bool?
    /// Whether the rules hold as many parts as were written (backend/seal.py). Not known for rules that weren't read from a file.
    private(set) var sealed = false

    private enum CodingKeys: String, CodingKey { case updated, nextReview, sourceUrl, summary, sections, disclaimer, otherSources, verifiedAgainst, quoted }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updated = try c.decodeIfPresent(String.self, forKey: .updated)
        nextReview = try c.decodeIfPresent(String.self, forKey: .nextReview)
        sourceUrl = try c.decodeIfPresent(String.self, forKey: .sourceUrl)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        sections = try c.decodeIfPresent([RegSection].self, forKey: .sections)
        disclaimer = try c.decodeIfPresent(String.self, forKey: .disclaimer)
        otherSources = try c.decodeIfPresent([LinkRef].self, forKey: .otherSources)
        verifiedAgainst = try c.decodeIfPresent(String.self, forKey: .verifiedAgainst)
        quoted = try c.decodeIfPresent(Bool.self, forKey: .quoted)
        sealed = try FeedCheck.JSON(from: decoder).object.map(FeedWhole.sealed) ?? false
    }

    /// Rules with a part missing are not shown at all: what is left could read as all there is. Same as `rules` in check.js.
    var whole: Bool {
        func text(_ s: String?) -> Bool { !(s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return sealed && text(summary) && !(sections ?? []).isEmpty && (sections ?? []).allSatisfy { text($0.name) && !($0.rules ?? []).isEmpty && ($0.rules ?? []).allSatisfy(text) }
    }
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
    /// Trout waters without SWPA generation data (no Schedule or Generation tabs), shown below the tailwaters.
    static let troutWaterIds = ["ouachita", "spring_river"]
}

/// index.json `trout_waters` and fishing/<id>.json `water`.
struct TroutWater: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let subtitle: String?
    let kind: String?
    let season: String?
    let lat: Double?
    let lon: Double?
}

/// docs/data/fishing/<id>.json for a trout water: the water, its regulations and map spec.
struct TroutWaterInfo: Codable {
    let water: TroutWater
    let regulations: Regulations?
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
