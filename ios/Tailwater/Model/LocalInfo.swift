import Foundation

/// "Know before you go" for one river (feed: local/<id>.json, from data/local/<id>.json).
/// Emergency contacts, safety, rising-water timing, flow notes and camping. Every field is optional so a
/// partial or older file still decodes. Decoded with convertFromSnakeCase.
struct LocalInfo: Codable, Hashable {
    let river: String
    let updated: String?
    let emergency: Emergency?
    let generationLine: Contact?
    let safety: Safety?
    let cellCoverage: String?
    let services: Services?
    let stocking: Stocking?
    let disclaimer: String?

    /// Trout stocked in one year, from the AGFC Trout Program Annual Report.
    struct Stocking: Codable, Hashable {
        let year: Int?
        let rows: [Row]?
        let total: Int?
        let note: String?
        let source: Source?
        struct Row: Codable, Hashable, Identifiable {
            var id: String { what }
            let what: String
            let count: Int
        }
        struct Source: Codable, Hashable {
            let name: String
            let url: String?
        }
    }

    struct Emergency: Codable, Hashable {
        let callFirst: String?
        let counties: [String]?
        let agfc: Contact?
        let hospitals: [Hospital]?
        let tip: String?
    }

    struct Contact: Codable, Hashable {
        let name: String
        let phone: String?
        let altPhone: String?
        let text: String?
        let note: String?
        let source: String?
    }

    struct Hospital: Codable, Hashable, Identifiable {
        var id: String { name }
        let name: String
        let address: String?
        let town: String?
        let note: String?
    }

    struct Safety: Codable, Hashable {
        let tips: [String]?
        let riseTimes: [RiseTime]?
        let riseSource: String?
        let riseNote: String?
        let flowNote: String?
        let flowSource: String?
    }

    struct RiseTime: Codable, Hashable, Identifiable {
        var id: String { place }
        let place: String
        let miles: Double?
        let hours: Double
        /// Optional printed range, e.g. "2–4 h", shown instead of the single estimate.
        let hoursText: String?

        var hoursLabel: String {
            if let hoursText, !hoursText.isEmpty { return hoursText }
            if hours < 1 { return "\(Int((hours * 60).rounded())) min" }
            let h = (hours * 2).rounded() / 2
            return h == h.rounded() ? "\(Int(h)) h" : String(format: "%.1f h", h)
        }
    }

    struct Services: Codable, Hashable {
        let camping: [Place]?
    }

    struct Place: Codable, Hashable, Identifiable {
        var id: String { name }
        let name: String
        let location: String?
        let note: String?
        let phone: String?
        let url: String?
        let source: String?
        enum CodingKeys: String, CodingKey { case name, location = "where", note, phone, url, source }
    }
}

enum Phone {
    /// tel: URL for a US number written any way ("501-250-0481", "911").
    static func url(_ s: String?) -> URL? {
        guard let s else { return nil }
        let digits = s.filter(\.isNumber)
        return (digits.count >= 10 || digits == "911") ? URL(string: "tel:\(digits)") : nil
    }
}

enum Feedback {
    static let address = "CRCaldwell@CRCaldwell.net"
    /// mailto: link that opens a correction email with the place already named in the subject.
    static func correctionURL(_ what: String) -> URL? {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: "Arkansas Tailwaters correction: \(what)"),
                        URLQueryItem(name: "body", value: "What's wrong or missing (parking, ramp, wading levels, cell service, a closed business):\n\n")]
        return c.url
    }
}
