import Foundation

// Mirrors `flies` and `fly_report` in docs/data/<dam>.json (backend/collect.py fly_report()).
// Every field is optional so older feeds and partial reports still decode.

struct FlyTop: Codable, Hashable {
    let name: String
    let note: String?
}

struct FlyItem: Codable, Hashable, Identifiable {
    var id: String { name + (size ?? "") }
    let name: String
    let size: String?
    let note: String?
    let src: String?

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

    static let draftLabel = "Draft seasonal list, weekly guide reports coming"
}

extension DamFeed {
    /// Short list for small screens (Apple TV panel, Watch): feed `flies`, else the report's top list.
    var topFlies: [FlyTop] { flies ?? flyReport?.top ?? [] }
}
