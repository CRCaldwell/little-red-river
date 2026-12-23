import Foundation

struct LakePoint: Identifiable {
    var id: Date { date }
    let date: Date
    let lakeFt: Double?
    let genMwh: Double?
}

/// A stretch of hours or days in a row without a generation reading.
struct LakeGap: Identifiable {
    var id: Date { start }
    let start: Date
    /// The end of the last missing hour or day.
    var end: Date
    var count: Int

    /// Points without a reading, and hours or days that are not in the list at all.
    static func find(_ pts: [LakePoint], hourly: Bool) -> [LakeGap] {
        func next(_ d: Date) -> Date { Dates.calendar.date(byAdding: hourly ? .hour : .day, value: 1, to: d) ?? d.addingTimeInterval(hourly ? 3600 : 86400) }
        var out: [LakeGap] = []
        func add(_ d: Date) {
            if let l = out.last, l.end == d { out[out.count - 1].end = next(d); out[out.count - 1].count += 1 }
            else { out.append(LakeGap(start: d, end: next(d), count: 1)) }
        }
        var due = pts.first?.date
        for p in pts {
            while let d = due, d < p.date { add(d); due = next(d) }
            if p.genMwh == nil { add(p.date) }
            due = next(p.date)
        }
        return out
    }

    /// Says which hours or days are missing: the newest three stretches by name, the rest by number.
    static func text(_ gaps: [LakeGap], hourly: Bool) -> String {
        func name(_ g: LakeGap) -> String {
            if !hourly { return g.count == 1 ? Dates.shortDay(g.start) : "\(Dates.shortDay(g.start)) to \(Dates.shortDay(g.end.addingTimeInterval(-43200)))" }
            let a = "\(Dates.shortDay(g.start)) \(Dates.hourLabel(Dates.hour(g.start)))", b = Dates.hourLabel(Dates.hour(g.end))
            return Dates.day.string(from: g.start) == Dates.day.string(from: g.end) ? "\(a)–\(b)" : "\(a) to \(Dates.shortDay(g.end)) \(b)"
        }
        let n = gaps.map(\.count).reduce(0, +), newest = gaps.suffix(3).reversed().map(name).joined(separator: ", ")
        let more = gaps.count > 3 ? " and \(gaps.count - 3) earlier gap\(gaps.count == 4 ? "" : "s")" : ""
        return "\(n) \(hourly ? "hour" : "day")\(n == 1 ? " is" : "s are") missing a generation reading (shown grey): \(newest)\(more). That does not mean zero."
    }
}
