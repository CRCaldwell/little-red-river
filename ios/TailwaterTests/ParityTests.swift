import XCTest
@testable import Tailwater

/// A simulated file as the collector publishes it (backend/seal.py): with the number of its parts, and of its fishing rules' own.
/// One that already says a number, or that isn't an object, stays as it is.
func seal(_ text: String) -> String {
    func size(_ v: Any?) -> Int {
        if let o = v as? [String: Any] { return o.reduce(0) { $1.key == "parts" ? $0 : $0 + 1 + size($1.value) } }
        return (v as? [Any])?.reduce(0) { $0 + 1 + size($1) } ?? 0
    }
    guard let f = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], !f.isEmpty else { return text }
    var t = text
    if let rules = f["regulations"] as? [String: Any], !rules.isEmpty, rules["parts"] == nil, let at = t.range(of: #""regulations": *\{"#, options: .regularExpression) {
        t.insert(contentsOf: "\"parts\":\(size(rules)),", at: at.upperBound)
    }
    if f["parts"] == nil, let at = t.range(of: "{") { t.insert(contentsOf: "\"parts\":\(size(f)),", at: at.upperBound) }
    return t
}
func seal(_ f: [String: Any]) throws -> Data { Data(seal(String(decoding: try JSONSerialization.data(withJSONObject: f), as: UTF8.self)).utf8) }

/// The shared cases (tests/parity/generate.mjs): one simulated feed after another, with what the web app concludes from it.
struct ParityCase: Decodable {
    struct Expect: Decodable {
        let status, text, observed, caution, releaseSub, releaseParts, next, lakeNote: String
        let release, gen, units, lake, vsFull, tailwater: Double?
        let lowWater: Bool?
        let today, tomorrow: [[FeedCheck.JSON]]
        let calm: [[Int]?]
        let outlook, gaps, strip: [String]
        let check: [String?]
        let oldSchedule, missing: String
        let historyHours, historyKnown: Int
    }
    let name, now, id: String
    private(set) var feed: String
    let expect: Expect?

    static func load(_ data: Data) throws -> [ParityCase] {
        struct File: Decodable { let cases: [ParityCase] }
        return try JSONDecoder().decode(File.self, from: data).cases.map { var c = $0; c.feed = seal(c.feed); return c }
    }

    /// Everything this app concludes differently from the web, empty when they agree.
    func differences() -> [String] {
        let now = Dates.time(self.now)!
        Dates.now = { now }
        defer { Dates.now = { Date() } }
        let feed = try? FeedCheck.parse(Data(self.feed.utf8), id: id)
        guard let e = expect else { return feed == nil ? [] : ["\(name): must be refused"] }
        guard let f = feed else { return ["\(name): was refused"] }
        var out: [String] = []
        func same<T: Equatable>(_ what: String, _ web: T, _ here: T) { if web != here { out.append("\(name), \(what): web \(web), here \(here)") } }
        func text(_ v: FeedCheck.JSON) -> String {
            switch v { case .bool(let b): return "\(b)"; case .number(let n): return "\(Int(n))"; default: return "nil" }
        }
        func cells(_ d: String) -> [String] { f.dayHours(d).map { "\($0.on),\($0.low),\($0.units.map(String.init) ?? "nil"),\($0.scheduled),\($0.unknown),\($0.chance)" } }
        let st = f.genStatus(), rel = f.releaseInfo(), levels = f.levels(), days = ["2026-12-22", "2026-12-23"]
        same("status", e.status, st.rawValue)
        same("words", e.text, st.label)
        same("observed", e.observed, f.observedText())
        same("caution", e.caution, f.caution())
        same("release", e.release, rel.cfs)
        same("release note", e.releaseSub, rel.sub)
        same("release parts", e.releaseParts, rel.parts)
        same("generation", e.gen, f.current.genMwh)
        same("units", e.units, f.current.unitsEquiv)
        same("lake", e.lake, levels.lake)
        same("lake against full pool", e.vsFull, levels.vsFull)
        same("lake time", e.lakeNote, levels.lakeNote)
        same("tailwater", e.tailwater, levels.tailwater)
        same("next", e.next, f.nextGeneration().summary())
        same("low water", e.lowWater, f.lowWater())
        same("today", e.today.map { $0.map(text).joined(separator: ",") }, cells(days[0]))
        same("tomorrow", e.tomorrow.map { $0.map(text).joined(separator: ",") }, cells(days[1]))
        same("calm", e.calm, days.map { f.calmHours($0).map { [$0.lowerBound, $0.upperBound] } })
        same("outlook", e.outlook, f.outlookDays(now: Dates.now()).prefix(4).map { f.outlookLine($0) })
        same("gaps", e.gaps, days.map { f.dayGap($0) })
        same("schedule check", e.check, days.map { f.scheduleCheck($0)?.text })
        same("old schedule", e.oldSchedule, f.oldScheduleNote())
        same("strip", e.strip, f.stripNotes())
        let blank = LakeGap.find(f.hours.map { LakePoint(date: $0.start, lakeFt: $0.lakeFt, genMwh: $0.genMwh) }, hourly: true)
        same("missing", e.missing, blank.isEmpty ? "" : LakeGap.text(blank, hourly: true))
        same("history", [e.historyHours, e.historyKnown], [f.hours.count, f.hours.filter { $0.genMwh != nil }.count])
        return out
    }
}

final class ParityTests: XCTestCase {
    static func cases() throws -> [ParityCase] {
        let url = try XCTUnwrap(Bundle(for: ParityTests.self).url(forResource: "parity_cases", withExtension: "json"))
        return try ParityCase.load(Data(contentsOf: url))
    }

    /// Every simulated feed leads to the same conclusions here as in the web app.
    func testSameConclusionsAsTheWeb() throws {
        let cases = try Self.cases()
        XCTAssertGreaterThan(cases.count, 90)
        for c in cases { for d in c.differences() { XCTFail(d) } }
    }
}
