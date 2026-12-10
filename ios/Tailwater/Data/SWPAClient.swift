import Foundation

/// One project's column from an SWPA generation schedule page.
struct SWPASchedule: Equatable {
    let date: String      // yyyy-MM-dd
    let mw: [Int]         // 24 values, index h = h:00-(h+1):00
}

/// Reads https://www.energy.gov/swpa/<day>.htm directly. Mirrors backend/swpa.py.
enum SWPAClient {
    static let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] // Calendar weekday 1...7

    static func today(code: String) async throws -> SWPASchedule {
        let wd = Dates.calendar.component(.weekday, from: Date())
        let url = URL(string: "https://www.energy.gov/swpa/\(days[wd - 1]).htm")!
        var req = URLRequest(url: url)
        req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let page = String(decoding: data, as: UTF8.self)
        return try parse(page: page, code: code)
    }

    enum ParseError: Error { case noHeader, noColumn, badRows }

    static func parse(page: String, code: String) throws -> SWPASchedule {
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
        var hours = [Int: [Int]]()
        for line in rest.components(separatedBy: .newlines) {
            let tok = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = tok.first else { continue }
            if first == "HR", codes == nil { codes = Array(tok.dropFirst()); continue }
            guard let cs = codes else { continue }
            if first == "TOT" { break }
            if let h = Int(first), (1...24).contains(h), tok.count == cs.count + 1 {
                hours[h] = tok.dropFirst().compactMap { Int($0) }
            }
        }
        guard let cs = codes, let col = cs.firstIndex(of: code) else { throw ParseError.noColumn }
        guard hours.count == 24 else { throw ParseError.badRows }
        return SWPASchedule(date: Dates.day.string(from: date), mw: (1...24).map { hours[$0]?[col] ?? 0 })
    }
}
