import Foundation

/// One project's column from an SWPA generation schedule page.
struct SWPASchedule: Equatable {
    let date: String      // yyyy-MM-dd
    let mw: [Int?]        // 24 values, index h = h:00-(h+1):00; nil only in a feed's copy
}

/// Reads https://www.energy.gov/swpa/<day>.htm directly. Mirrors backend/swpa.py.
enum SWPAClient {
    static let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] // Calendar weekday 1...7

    /// The page SWPA keeps for one weekday ("sun"..."sat").
    static func url(_ day: String) -> URL { URL(string: "https://www.energy.gov/swpa/\(day).htm")! }

    static func today(code: String) async throws -> SWPASchedule {
        let wd = Dates.calendar.component(.weekday, from: Date())
        return try parse(page: try await fetch(days[wd - 1]), code: code)
    }

    /// Every weekday page, keyed by the date printed in each page's own header (yyyy-MM-dd), all projects.
    /// SWPA reuses one page per weekday and overwrites it when it posts the next one, so until then the
    /// "sun" page still holds LAST Sunday. Keying by the printed date means a stale page lands on its old
    /// date and is never shown as the upcoming day. Pages that fail to load or parse are left out; when none
    /// came, it throws the reason.
    static func allPages(_ which: [String] = days) async throws -> [String: [String: [Int?]]] {
        try await withThrowingTaskGroup(of: Result<(String, [String: [Int?]]), Error>.self) { group in
            for d in which {
                group.addTask {
                    do {
                        let p = try parseAll(page: try await fetch(d))
                        return .success((p.date, p.columns))
                    } catch { return .failure(error) }
                }
            }
            var out: [String: [String: [Int?]]] = [:], failure: Error?
            for try await r in group {
                switch r {
                case .success(let p): out[p.0] = p.1
                case .failure(let e): failure = e
                }
            }
            if out.isEmpty, let failure { throw failure }
            return out
        }
    }

    private static func fetch(_ day: String) async throws -> String {
        var req = URLRequest(url: url(day))
        req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await Download.data(for: req)
        return String(decoding: data, as: UTF8.self)
    }

    enum ParseError: Error { case noHeader, noColumn, badRows }

    static func parse(page: String, code: String) throws -> SWPASchedule {
        let p = try parseAll(page: page)
        guard let mw = p.columns[code] else { throw ParseError.noColumn }
        return SWPASchedule(date: p.date, mw: mw)
    }

    /// The page's own date (yyyy-MM-dd) and every project's 24 hourly MW values.
    static func parseAll(page: String) throws -> (date: String, columns: [String: [Int?]]) {
        var text = page.replacingOccurrences(of: "(?is)<script.*?</script>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")

        let header = try NSRegularExpression(pattern: #"PROJECTED\s+LOADING\s+SCHEDULE\s+([A-Z]+)\s+([A-Z]+)\s+(\d{1,2}),\s*(\d{4})"#)
        let ns = text as NSString
        guard let m = header.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { throw ParseError.noHeader }
        let month = ns.substring(with: m.range(at: 2)).capitalized
        let day = ns.substring(with: m.range(at: 3))
        let year = ns.substring(with: m.range(at: 4))
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = Dates.central
        df.dateFormat = "MMMM d yyyy"
        guard let date = df.date(from: "\(month) \(day) \(year)") else { throw ParseError.noHeader }

        let rest = ns.substring(from: m.range.location + m.range.length)
        var codes: [String]?
        var hours = [Int: [Int?]]()
        for line in rest.components(separatedBy: .newlines) {
            let tok = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = tok.first else { continue }
            if first == "HR", codes == nil { codes = Array(tok.dropFirst()); continue }
            guard let cs = codes else { continue }
            if first == "TOT" { break }
            if let h = Int(first), (1...24).contains(h), tok.count == cs.count + 1 {
                // A page with a value that can't be read is not used at all, as in backend/swpa.py: what was read before stays.
                hours[h] = try tok.dropFirst().map { guard let mw = Int($0) else { throw ParseError.badRows }; return mw }
            }
        }
        guard let cs = codes else { throw ParseError.noColumn }
        guard hours.count == 24 else { throw ParseError.badRows }
        var columns: [String: [Int?]] = [:]
        for (i, c) in cs.enumerated() { columns[c] = (1...24).map { h in hours[h].flatMap { i < $0.count ? $0[i] : nil } } }
        return (Dates.day.string(from: date), columns)
    }
}
