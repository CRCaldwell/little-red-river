import Foundation

// Generation wording, the same as the web app (docs/app/js/gen.js). Every feed has been through FeedCheck first.

/// The next stretch of generation, or why there is none to name.
struct NextGen: Equatable {
    struct Window: Equatable {
        let date: String        // yyyy-MM-dd, Central
        let startHour: Int      // first hour (0-23)
        let endHour: Int        // last hour, inclusive
        let scheduled: Bool     // true = SWPA schedule, false = forecast
        let units: Int?         // scheduled units, or the forecast's likely units
        let probability: Double? // forecast odds (peak hour) when not scheduled
    }
    struct Odds: Equatable { let date: String, p: Double }
    var window: Window?
    var low = false             // only low output (under half a unit) is scheduled
    var odds: Odds?             // the likeliest day we only have odds for
    var noData: [String] = []   // days ahead nobody has told us about
    var partial: [String] = []  // days with some hours missing

    /// "None planned" is only said when every hour of the 7 days has a schedule or a forecast.
    func summary(now: Date = Dates.now()) -> String {
        func days(_ a: [String]) -> String { a.map { Dates.dayLabel($0, now: now) }.joined(separator: ", ") }
        guard let w = window else {
            if let o = odds { return "Hours not known · \(Dates.percent(o.p)) chance of generation \(Dates.dayLabel(o.date, now: now))" }
            if noData.count == 7 { return "Schedule unavailable · forecast unavailable" }
            var gaps: [String] = []
            if !noData.isEmpty { gaps.append("no schedule or forecast for \(days(noData))") }
            if !partial.isEmpty { gaps.append("incomplete schedule or forecast for \(days(partial))") }
            if !gaps.isEmpty { return "Unknown · " + gaps.joined(separator: " · ") }
            return low ? "Only low output (under half a unit) scheduled in the next 7 days" : "None planned or likely in the next 7 days"
        }
        let running = w.scheduled && w.date == Dates.day.string(from: now) && w.startHour <= Dates.hour(now)
        let base = running ? "Scheduled until \(Dates.hourLabel(w.endHour + 1))"
                           : "\(Dates.dayLabel(w.date, now: now)) \(Dates.hourLabel(w.startHour))–\(Dates.hourLabel(w.endHour + 1))"
        let gap = (noData.isEmpty ? "" : " · no data for \(days(noData))") + (partial.isEmpty ? "" : " · some hours missing for \(days(partial))")
        if w.scheduled { return base + (w.units.map { " · " + Self.units($0) } ?? "") + gap }
        if let u = w.units { return base + " · likely \(Self.units(u))" + gap }
        return base + (w.probability.map { " (\(Dates.percent($0)))" } ?? "") + gap
    }

    static func units(_ n: Int) -> String { "\(n) unit\(n == 1 ? "" : "s")" }

    /// Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm". The gaps are never swallowed.
    static func stretches(_ hours: [Int]) -> String {
        var runs: [(Int, Int)] = []
        for h in hours { if let last = runs.last, last.1 == h { runs[runs.count - 1].1 = h + 1 } else { runs.append((h, h + 1)) } }
        return runs.map { "\(Dates.hourLabel($0.0))–\(Dates.hourLabel($0.1))" }.joined(separator: ", ")
    }
}

/// Total release in words. The total is never guessed from the turbines alone.
struct ReleaseInfo { let cfs: Double?, sub: String, parts: String, anyKnown: Bool }

extension DamFeed {
    static let unknownNote = "Current water conditions cannot be verified."

    /// Next stretch of generation, looking 7 days ahead: SWPA's schedule when posted, otherwise our forecast.
    func nextGeneration(now: Date = Dates.now(), likelyAt threshold: Double = 0.5) -> NextGen {
        var out = NextGen()
        for offset in 0..<7 {
            let date = Dates.add(offset, to: now), first = offset == 0 ? Dates.hour(now) : 0
            let cells = dayHours(date, likelyAt: threshold), ahead = cells[first...]
            if ahead.allSatisfy({ $0.unknown }) { out.noData.append(date); continue }
            if ahead.contains(where: { $0.unknown }) { out.partial.append(date) }
            if ahead.contains(where: { $0.low }) { out.low = true }
            guard let s = ahead.firstIndex(where: { $0.on }) else {
                if ahead.contains(where: { $0.chance }) {
                    // Today's daily chance includes hours already gone, so today only the hours left count.
                    let day = offset > 0 ? forecast.first { $0.date == date }?.pGenerate ?? 0 : 0
                    let p = max(day, ahead.map { $0.chance ? $0.p ?? 0 : 0 }.max() ?? 0)
                    if p >= 0.2 && p > (out.odds?.p ?? 0) { out.odds = .init(date: date, p: p) } // 20% = "Possible generation" in the outlook
                }
                continue
            }
            var e = s
            while e + 1 < 24 && cells[e + 1].on && cells[e + 1].scheduled == cells[s].scheduled { e += 1 }
            let run = cells[s...e], units = run.map { $0.units ?? 0 }.max() ?? 0
            out.window = .init(date: date, startHour: s, endHour: e, scheduled: cells[s].scheduled, units: units > 0 ? units : nil,
                               probability: cells[s].scheduled ? nil : run.compactMap(\.p).max())
            out.low = false; out.odds = nil
            return out
        }
        return out
    }

    /// When the readings were measured. This is never the time the feed was published. Empty when there is no reading.
    func observedText(now: Date = Dates.now()) -> String {
        guard let o = observed(now: now) else { return "" }
        let h = o.minutes / 60
        return o.late ? "Data delayed · observed at \(Dates.clock(o.end, now: now)) (\(h < 48 ? "\(h) hours ago" : "\(h / 24) days ago"))"
                      : "Observed: \(Dates.clock(o.end, now: now)) · \(o.minutes) min ago"
    }

    /// What a reader must know beside the status, or empty.
    func caution(now: Date = Dates.now()) -> String {
        switch genStatus(now: now) {
        case .unknown: return Self.unknownNote
        case .delayed: return "These are the last readings received. \(Self.unknownNote)"
        case .release: return "Water is being released without generation."
        case .due, .soon: return "No generation in the last hour observed."
        case .on, .low, .off: return ""
        }
    }

    func releaseInfo(now: Date = Dates.now()) -> ReleaseInfo {
        func cfs(_ v: Double?) -> String { v.map { "\(Dates.whole($0)) cfs" } ?? "unknown" }
        let c = current, parts = "Turbine \(cfs(c.turbineCfs)) · spillway \(cfs(c.spillCfs))"
        if let r = c.releaseCfs {
            switch c.releaseSource {
            case "calculated": return ReleaseInfo(cfs: r, sub: "calculated", parts: "Calculated: turbine + spillway. " + parts, anyKnown: true)
            case "reported": return ReleaseInfo(cfs: r, sub: "", parts: "Reported by the Corps. " + parts, anyKnown: true)
            default: return ReleaseInfo(cfs: r, sub: "", parts: parts, anyKnown: true)
            }
        }
        let last = lastRelease(now: now)
        let was = last.map { ". Last total: \(cfs($0.cfs))\($0.source == "calculated" ? " (calculated)" : "") at \(Dates.clock($0.end, now: now))" } ?? ""
        return ReleaseInfo(cfs: nil, sub: "total unavailable", parts: "Total release unavailable. " + parts + was, anyKnown: c.turbineCfs != nil || c.spillCfs != nil || last != nil)
    }

    /// Which flies suit the water: true = low water, false = generation, nil = we can't tell. Needs a known total release.
    func lowWater(now: Date = Dates.now()) -> Bool? {
        let st = genStatus(now: now)
        if st == .on || st == .release { return false }
        guard st == .off || st == .soon || st == .low else { return nil }
        let cell = dayHours(Dates.day.string(from: now))[Dates.hour(now)]
        if st == .low && cell.on && cell.scheduled { return false } // a scheduled run is starting up: the water is about to rise
        return current.releaseCfs.map { $0 < (dam.unitCfs ?? 3000) / 2 }
    }

    /// What the two-day strip can't show as bars: missing hours, and hours we only have odds for.
    func stripNotes(now: Date = Dates.now()) -> [String] {
        let days = [("today", dayHours(Dates.add(0, to: now))), ("tomorrow", dayHours(Dates.add(1, to: now)))]
        let none = days.filter { $0.1.allSatisfy { $0.unknown } }.map { $0.0 }
        let some = days.filter { d in d.1.contains { $0.unknown } && !d.1.allSatisfy { $0.unknown } }.map { $0.0 }
        var out: [String] = []
        if !none.isEmpty { out.append("Schedule and forecast unavailable for \(none.joined(separator: " or ")).") }
        if !some.isEmpty { out.append("Some hours of the schedule or forecast are missing for \(some.joined(separator: " or ")).") }
        for (name, cells) in days {
            let ahead = Array(cells[(name == "today" ? Dates.hour(now) : 0)...])
            if ahead.contains(where: { $0.chance }) { out.append("Only the odds are known for \(name): up to \(Dates.percent(ahead.compactMap(\.p).max() ?? 0)) in \(name == "today" ? "any remaining" : "any") hour.") }
        }
        return out
    }

    /// SWPA's hours for a day, or nil when none are posted. Single hours can still be nil.
    func scheduledMw(_ date: String) -> [Double?]? { schedule.first { $0.date == date }.flatMap { $0.isPosted ? $0.scheduledMw : nil } }

    /// The last 48 hours, with hours the feed doesn't have kept as gaps, so 40 readings are never "the last 48 hours".
    var last48: [HourObs] {
        let got = Array(hours.suffix(48))
        guard let first = got.first?.start else { return [] }
        return (0..<(48 - got.count)).map { HourObs(start: first.addingTimeInterval(Double(got.count - 48 + $0) * 3600)) } + got
    }

    /// The reading to save with a pin: none when it is unknown or old.
    func readingForPin(now: Date = Dates.now()) -> Current? {
        let st = genStatus(now: now)
        return st == .unknown || st == .delayed ? nil : current
    }

    /// One line for a forecast day. The posted schedule outranks our forecast, and a missing summary field never turns
    /// the hourly units into "no generation".
    func outlookLine(_ d: ForecastDay) -> String {
        let cells = dayHours(d.date)
        func say(_ l: [Int]) -> String { let n = l.max() ?? 0; return n == 0 ? "" : " \(l.contains { $0 != n } ? "up to " : "")\(NextGen.units(n))" }
        let run = cells.indices.filter { cells[$0].scheduled && cells[$0].on }
        if !run.isEmpty { return "Scheduled\(say(run.map { cells[$0].units ?? 0 })), \(NextGen.stretches(run))" }
        if cells.contains(where: { $0.low }) { return "Low output scheduled" }
        let on = d.likelyUnits.indices.filter { (d.likelyUnits[$0] ?? 0) > 0 }
        if !on.isEmpty { return "Likely\(say(on.map { Int(d.likelyUnits[$0]!.rounded()) })), \(NextGen.stretches(on))" }
        if d.likelyUnits.allSatisfy({ $0 != nil }) { return "Likely no generation" }
        guard let day = d.pGenerate else { return "Forecast unavailable" }
        let p = max(day, d.hourlyP.compactMap { $0 }.max() ?? 0)
        if p < 0.2 && d.hourlyP.contains(where: { $0 == nil }) { return "Low chance, but hourly forecast is incomplete" }
        return p >= 0.5 ? "Generation likely" : p >= 0.2 ? "Possible generation" : "Likely calm"
    }

    /// The feed with SWPA pages read more recently than it was built. A page replaces the whole day it is dated for.
    func withSchedule(_ pages: [String: [Int?]]) -> DamFeed {
        var f = self
        for (date, page) in pages where page.count == 24 {
            let mw = page.map { v in v.flatMap { $0 >= 0 ? Double($0) : nil } }
            if mw.allSatisfy({ $0 == nil }) { continue } // a page with no readable hour says nothing about the day
            if let i = f.schedule.firstIndex(where: { $0.date == date }) { f.schedule[i].scheduledMw = mw }
            else { f.schedule.append(ScheduleDay(date: date, scheduledMw: mw, actualMwh: Array(repeating: nil, count: 24), versions: nil)) }
        }
        f.schedule.sort { $0.date < $1.date }
        return f
    }
}
