import Foundation

/// The next stretch of generation: scheduled by SWPA when the schedule is posted, otherwise likely per our forecast.
struct GenWindow: Equatable {
    let date: String        // yyyy-MM-dd, Central
    let startHour: Int      // first hour (0-23)
    let endHour: Int        // last hour, inclusive
    let scheduled: Bool     // true = SWPA schedule, false = forecast
    let probability: Double? // forecast odds (peak hour) when not scheduled

    func dayLabel(now: Date = Date()) -> String {
        let today = Dates.day.string(from: now)
        if date == today { return "Today" }
        if let t = Dates.calendar.date(byAdding: .day, value: 1, to: now), date == Dates.day.string(from: t) { return "Tomorrow" }
        guard let d = Dates.day.date(from: date) else { return date }
        let f = DateFormatter()
        f.timeZone = Dates.central
        f.dateFormat = "EEE"
        return f.string(from: d)
    }

    var hoursLabel: String { "\(Dates.hourLabel(startHour))–\(Dates.hourLabel((endHour + 1) % 24))" }

    func summary(now: Date = Date()) -> String {
        let base = "\(dayLabel(now: now)) \(hoursLabel)"
        if scheduled { return base }
        return base + (probability.map { " (\(Int(($0 * 100).rounded()))%)" } ?? "")
    }
}

extension DamFeed {
    /// True when the latest hour shows the turbines running.
    var isGenerating: Bool { (current.genMwh ?? 0) > 0 || (current.unitsEquiv ?? 0) > 0.05 }

    /// Next generation window from `now`, looking up to 7 days ahead.
    /// - Parameter liveToday: today's SWPA schedule fetched directly (fresher than the feed), if any.
    func nextGeneration(now: Date = Date(), liveToday: [Int]? = nil, likelyAt threshold: Double = 0.5) -> GenWindow? {
        let hourNow = Dates.calendar.component(.hour, from: now)
        for offset in 0..<7 {
            guard let day = Dates.calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let date = Dates.day.string(from: day)
            let first = offset == 0 ? hourNow : 0
            let sched = (offset == 0 ? liveToday : nil) ?? schedule.first(where: { $0.date == date })?.scheduledMw
            if let s = sched, s.count == 24 {
                if let w = Self.firstRun(in: s.map { $0 > 0 }, from: first) {
                    return GenWindow(date: date, startHour: w.0, endHour: w.1, scheduled: true, probability: nil)
                }
                continue   // schedule posted and nothing (more) planned that day
            }
            if let fc = forecast.first(where: { $0.date == date }), fc.hourlyP.count == 24,
               let w = Self.firstRun(in: fc.hourlyP.map { $0 >= threshold }, from: first) {
                let peak = fc.hourlyP[w.0...w.1].max()
                return GenWindow(date: date, startHour: w.0, endHour: w.1, scheduled: false, probability: peak)
            }
        }
        return nil
    }

    private static func firstRun(in on: [Bool], from start: Int) -> (Int, Int)? {
        guard start < on.count, let s = on[start...].firstIndex(of: true) else { return nil }
        var e = s
        while e + 1 < on.count && on[e + 1] { e += 1 }
        return (s, e)
    }
}
