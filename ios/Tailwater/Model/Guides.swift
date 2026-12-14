import Foundation

/// Guides, shops and lodges for one tailwater (data/guides/<dam_id>.json).
/// Links only: the app never embeds Facebook or Instagram content.
struct GuideDirectory: Codable {
    var damId: String
    var updated: String?
    var disclaimer: String?
    var entries: [GuideEntry]

    /// Bundled copy, so the list shows offline and before the feed has it.
    static func bundled(_ id: String) -> GuideDirectory? {
        let name = "guides_\(id)"
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Guides")
                ?? Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        return try? d.decode(GuideDirectory.self, from: data)
    }
}

struct GuideEntry: Codable, Identifiable, Hashable {
    var name: String
    var kind: String
    var rivers: [String]
    var website: String?
    var facebook: String?
    var instagram: String?
    var booking: String?
    var phone: String?
    var town: String?
    var note: String?
    var verified: Bool?
    var source: String?
    var checked: String?

    var id: String { name }

    var kindLabel: String {
        switch kind {
        case "guide": return "Guide service"
        case "shop": return "Fly shop"
        case "lodge": return "Lodge"
        default: return kind.capitalized
        }
    }
    var symbol: String {
        switch kind {
        case "shop": return "storefront"
        case "lodge": return "house.lodge"
        default: return "figure.fishing"
        }
    }
    var phoneURL: URL? {
        guard let p = phone else { return nil }
        let digits = p.filter(\.isNumber)
        return digits.count >= 10 ? URL(string: "tel:\(digits)") : nil
    }
}
