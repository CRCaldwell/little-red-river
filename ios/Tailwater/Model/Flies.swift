import Foundation

// Mirrors `flies` and `fly_report` in docs/data/<dam>.json (backend/collect.py fly_report()).
// Every field is optional so older feeds and partial reports still decode.

struct FlyTop: Codable, Hashable {
    let name: String
    let note: String?
}

/// A link to a fly shop's own online store showing this fly ("See it"). The shop's photos, the shop's sale.
struct SeeIt: Codable, Hashable, Identifiable {
    var id: String { url }
    let shop: String
    let url: String
}

/// A recent report that also names a listed fly.
struct InReports: Codable, Hashable {
    let source: String?
    let date: String?
    let url: String?
}

struct FlyItem: Codable, Hashable, Identifiable {
    var id: String { name + (size ?? "") }
    let name: String
    let size: String?
    let note: String?
    let src: String?
    var inReports: InReports? = nil
    var seeIt: [SeeIt]? = nil

    /// "Zebra Midge #16-18" (or "Marabou jig 1/16-1/8 oz" for lure weights).
    var label: String {
        guard let s = size, !s.isEmpty else { return name }
        return s.hasSuffix("oz") ? "\(name) \(s)" : "\(name) #\(s)"
    }
}

struct FlySource: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let url: String?
    let date: String?
}

/// The fly a fresh report says is working (label "Hot fly"), else the #1 on a ranked shop list ("Top pick").
/// The feed leaves it out when no report is under 14 days old, so it is never stale.
struct HotFly: Codable, Hashable {
    let name: String
    let size: String?
    let color: String?
    let label: String?
    let kind: String?
    let why: String?
    let also: [String]?
    let source: String?
    let reporter: String?
    let date: String?
    let url: String?
    let seeIt: [SeeIt]?

    var title: String {
        guard let s = size, !s.isEmpty else { return name }
        return "\(name) #\(s)"
    }
}

/// A fly a recent report names that isn't on our seasonal list.
struct ReportedFly: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let size: String?
    let source: String?
    let date: String?
    let url: String?
    let seeIt: [SeeIt]?
}

struct FlyReport: Codable {
    let season: String?
    let summary: String?
    let lowWater: [FlyItem]?
    let generation: [FlyItem]?
    let spin: [FlyItem]?
    let sources: [FlySource]?
    let regulationsNote: String?
    let updated: String?
    let top: [FlyTop]?
    var hotFly: HotFly? = nil
    var alsoReported: [ReportedFly]? = nil

    static let draftLabel = "Seasonal list reviewed by hand; flies marked \"In reports\" were named by a guide or shop in the last 30 days"
}

extension DamFeed {
    /// Short list for small screens (Apple TV panel, Watch): feed `flies`, else the report's top list.
    var topFlies: [FlyTop] { flies ?? flyReport?.top ?? [] }
}
