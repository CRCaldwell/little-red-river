import Foundation

// Generation wording, the same as the web app (docs/app/js/gen.js). Every feed has been through FeedCheck first.

/// Our forecast's chance of generation for a day: `p` = its daily figure, `top` = the highest of its hourly figures. They
/// come from separate models and are never mixed: the hourly one is always named as such.
struct Odds: Equatable {
    let p: Double?, top: Double?, part: Bool
    var from: String? // when a forecast more than 3 hours old was made

    var text: String {
        let high = p.map { Self.topHour($0, top) } ?? ""
        return (p.map { "forecast generation probability \(Self.percent($0))\(high.isEmpty ? "" : " (\(high))")" }
                ?? "highest hourly forecast probability \(Self.percent(top ?? 0))") + (part ? " (hourly forecast incomplete)" : "")
            + (from.map { " (delayed forecast from \($0))" } ?? "")
    }
    /// "highest hour 83%" when one hour is likelier than the figure for the whole day, which would otherwise hide it.
    static func topHour(_ p: Double, _ top: Double?) -> String {
        guard let top, (top * 100).rounded() > (p * 100).rounded() else { return "" }
        return "highest hour \(percent(top))"
    }
    static func percent(_ p: Double) -> String { p > 0 && p < 0.005 ? "under 1%" : Dates.percent(p) }
}

/// The next stretch of generation, or why there is none to name.
struct NextGen: Equatable {
    struct Window: Equatable {
        let date: String        // yyyy-MM-dd, Central
        let startHour: Int      // first hour (0-23)
        let endHour: Int        // last hour, inclusive
        let scheduled: Bool     // true = SWPA schedule, false = forecast
        var old = false         // that schedule was not rechecked in the last 3 hours
        let units: Int?         // scheduled units, or the forecast's likely units
        let probability: Double? // forecast odds (peak hour) when not scheduled
        var from: String?       // when a forecast more than 3 hours old was made
        var later = PastMidnight()
    }
    /// Where a run that is still on at midnight ends (web: pastMidnight).
    struct PastMidnight: Equatable {
        var end: (date: String, hour: Int)? // the day and the hour (1-24) it stops; nil when it stops the same day
        var more = false        // the schedule itself stops there, so nobody has said whether the water does
        var units = 0           // the most units after midnight
        var old = false

        static func == (a: Self, b: Self) -> Bool {
            a.end?.date == b.end?.date && a.end?.hour == b.end?.hour && a.more == b.more && a.units == b.units && a.old == b.old
        }
    }
    /// A day without a complete, verified schedule: why, and what our forecast says. A forecast never closes such a day.
    struct OpenDay: Equatable { let date: String, why: String, odds: Odds? }
    var window: Window?
    var low: String?            // the first day with only low output (under half a unit) scheduled
    var open: [OpenDay] = []
    var noData: [String] = []   // days ahead nobody has told us about
    var partial: [String] = []  // days with some hours missing
    var ran = false             // today's schedule had generation in the hours already gone, so nothing ahead means "no more"

    /// "No generation scheduled" only covers days with a complete, verified SWPA schedule.
    func summary(now: Date = Dates.now()) -> String {
        func days(_ a: [String]) -> String { a.map { Dates.dayLabel($0, now: now) }.joined(separator: ", ") }
        func mid(_ d: String) -> String { // "today", "tomorrow" inside a sentence
            let l = Dates.dayLabel(d, now: now)
            return l.hasPrefix("To") ? "to" + l.dropFirst(2) : l
        }
        let today = Dates.add(0, to: now)
        guard let w = window else {
            if noData.count == 7 { return "Schedule unavailable · forecast unavailable" }
            func none(_ d: String) -> String { low.map { $0 <= d } ?? false ? "Only low output (under half a unit) \(ran ? "still " : "")scheduled" : "No \(ran ? "more " : "")generation scheduled" }
            guard let gap = open.first else { return "\(none(Dates.add(6, to: now))) in the next 7 days" }
            let last = (0..<7).map { Dates.add($0, to: now) }.last { $0 < gap.date }
            let top = open.reduce(gap) { ($1.odds?.p ?? 0) > ($0.odds?.p ?? 0) ? $1 : $0 }, p = top.odds?.p ?? 0 // the first of the likeliest
            return (last.map { "\(none($0)) \($0 == today ? "today" : "through \(mid($0))"). " } ?? "")
                + "\(Dates.dayLabel(gap.date, now: now)): \(gap.why); \(gap.odds?.text ?? "forecast unavailable")"
                + (top != gap && p >= 0.2 ? ". Highest day: \(Dates.percent(p)) \(mid(top.date))" + (gap.odds == nil ? top.odds?.from.map { " (delayed forecast from \($0))" } ?? "" : "") : "")
                + (low.map { $0 >= gap.date ? ". Low output scheduled \(mid($0))" : "" } ?? "")
        }
        let running = w.scheduled && w.date == today && w.startHour <= Dates.hour(now)
        // "3am", "tomorrow 3am", "Sat, Dec 26 12am": a run can go on past midnight. A full day ends at 12am of the next one.
        let stop = w.later.end.map { "\(mid($0.hour == 24 ? Dates.dayAfter($0.date) : $0.date)) \(Dates.hourLabel($0.hour))" } ?? Dates.hourLabel(w.endHour + 1)
        let base = running ? "Scheduled until \(w.later.more ? "at least " : "")\(stop)"
                           : "\(Dates.dayLabel(w.date, now: now)) \(Dates.hourLabel(w.startHour))–\(stop)\(w.later.more ? " or later" : "")"
        let units = w.units.map { (w.later.units > $0 ? "up to " : "") + Self.units(max($0, w.later.units)) }
        let gap = (noData.isEmpty ? "" : " · no data for \(days(noData))") + (partial.isEmpty ? "" : " · some hours missing for \(days(partial))")
        if w.scheduled {
            let unsure = open.map(\.date).filter { !noData.contains($0) && !partial.contains($0) }
            return base + (units.map { " · " + $0 } ?? "")
                + (w.old ? " · schedule not verified" : unsure.isEmpty ? "" : " · no confirmed schedule for \(days(unsure))") + gap
        }
        return base + (units.map { " · likely \($0)" } ?? w.probability.map { " (\(Dates.percent($0)))" } ?? "") + " · no confirmed schedule"
            + (w.from.map { " · delayed forecast from \($0)" } ?? "") + gap
    }

    static func units(_ n: Int) -> String { "\(n) unit\(n == 1 ? "" : "s")" }

    /// Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm", and all 24 are "all day". The gaps are never swallowed.
    static func stretches(_ hours: [Int]) -> String {
        var runs: [(Int, Int)] = []
        for h in hours { if let last = runs.last, last.1 == h { runs[runs.count - 1].1 = h + 1 } else { runs.append((h, h + 1)) } }
        return runs.map { $0 == (0, 24) ? "all day" : "\(Dates.hourLabel($0.0))–\(Dates.hourLabel($0.1))" }.joined(separator: ", ")
    }

    /// A day of the two-day strip in words, for VoiceOver (web: dayWords).
    static func words(_ cells: [HourCell]) -> String {
        func at(_ want: (HourCell) -> Bool) -> String { stretches(cells.indices.filter { want(cells[$0]) }.map { $0 - cells.startIndex }) }
        let parts = [("generation scheduled", at { $0.on && $0.scheduled }), ("low output scheduled", at { $0.low && $0.scheduled }),
                     ("generation likely by our forecast, no schedule", at { $0.on && !$0.scheduled }),
                     ("no schedule, only a chance of generation", at { $0.chance }), ("no schedule or forecast", at { $0.unknown })]
            .filter { !$0.1.isEmpty }.map { "\($0.0) \($0.1)" }
        return (parts.isEmpty ? "no generation scheduled" : parts.joined(separator: "; ")) + (cells.contains { $0.old } ? " (schedule not verified)" : "")
    }
}

extension ForecastDay {
    /// The headline when no hour is expected to run. It never says "no generation": the units and the chance come from separate
    /// models, so the chance always stands beside it. An hourly figure is always named as one (see Odds).
    var noHours: String {
        let top = hourlyP.compactMap { $0 }.max(), none = "No particular hours predicted"
        guard let p = pGenerate else { return none + (top.map { ". Highest hourly chance: \(Odds.percent($0))" } ?? "") }
        let high = Odds.topHour(p, top)
        return "\(none). Chance of generation: \(Odds.percent(p))" + (high.isEmpty ? "" : " (\(high))")
    }

    /// The bars of a forecast day in words, hour by hour: the same numbers as the web's table "Every hour in numbers".
    /// The units and the chance come from separate models, so 0 units is only a number here, never "no generation".
    var inWords: String {
        func hour(_ h: Int) -> String {
            var says: [String] = []
            if h < likelyUnits.count, let u = likelyUnits[h].map({ Int($0.rounded()) }) { says.append("\(u) unit-equivalent\(u == 1 ? "" : "s") predicted") }
            if h < hourlyP.count, let p = hourlyP[h] { says.append("\(Dates.percent(p)) chance of generation") }
            return says.isEmpty ? "no forecast" : says.joined(separator: ", ")
        }
        var runs: [(says: String, hours: [Int])] = []
        for h in 0..<24 { if runs.last?.says == hour(h) { runs[runs.count - 1].hours.append(h) } else { runs.append((hour(h), [h])) } }
        return "Hourly forecast: " + runs.map { "\($0.says) \(NextGen.stretches($0.hours))" }.joined(separator: "; ") + "."
    }
}

/// Total release in words. The total is never guessed from the turbines alone.
struct ReleaseInfo { let cfs: Double?, sub: String, parts: String, anyKnown: Bool }

extension DamFeed {
    /// Stands beside flow and generation in every state, also while loading and after a failure (R1 W-02).
    static let safetyNote = "Generation and river levels can change without notice. This app does not establish that it is safe to enter the river."
    static let unknownNote = "Current water conditions cannot be verified."

    /// Next stretch of generation, looking 7 days ahead: SWPA's schedule when posted, otherwise our forecast.
    func nextGeneration(now: Date = Dates.now(), likelyAt threshold: Double = 0.5) -> NextGen {
        var out = NextGen()
        for offset in 0..<7 {
            let date = Dates.add(offset, to: now), first = offset == 0 ? Dates.hour(now) : 0
            let cells = dayHours(date, likelyAt: threshold, now: now), ahead = cells[first...], odds = dayOdds(date, now: now)
            if offset == 0 { out.ran = cells[..<first].contains { $0.on && $0.scheduled } }
            if ahead.allSatisfy({ $0.unknown }) && odds == nil { out.noData.append(date) }
            else if ahead.contains(where: { $0.unknown }) { out.partial.append(date) }
            if out.low == nil && ahead.contains(where: { $0.low }) { out.low = date }
            if let s = ahead.firstIndex(where: { $0.on }) {
                var e = s
                while e + 1 < 24 && cells[e + 1].on && cells[e + 1].scheduled == cells[s].scheduled { e += 1 }
                let run = cells[s...e], units = run.map { $0.units ?? 0 }.max() ?? 0
                let later = pastMidnight(date, end: e, scheduled: cells[s].scheduled, likelyAt: threshold, now: now)
                out.window = .init(date: date, startHour: s, endHour: e, scheduled: cells[s].scheduled, old: cells[s].old || later.old, units: units > 0 ? units : nil,
                                   probability: cells[s].scheduled ? nil : run.compactMap(\.p).max(),
                                   from: cells[s].scheduled ? nil : forecastAge(now: now).from, later: later)
                out.low = nil
                return out
            }
            if let why = Self.scheduleGap(ahead) { out.open.append(.init(date: date, why: why, odds: odds)) }
        }
        return out
    }

    /// Follows a run that is still on in the last hour of a day into the days after it.
    private func pastMidnight(_ day: String, end: Int, scheduled: Bool, likelyAt threshold: Double, now: Date) -> NextGen.PastMidnight {
        var out = NextGen.PastMidnight()
        guard end == 23 else { return out }
        var date = Dates.dayAfter(day)
        while true {
            let cells = dayHours(date, likelyAt: threshold, now: now), on = cells.prefix { $0.on && $0.scheduled == scheduled }
            if !on.isEmpty {
                out.end = (date, on.count)
                out.units = max(out.units, on.map { $0.units ?? 0 }.max() ?? 0)
                out.old = out.old || on.contains { $0.old }
            }
            if on.count < cells.count {
                out.more = scheduled && !cells[on.count].scheduled
                return out
            }
            date = Dates.dayAfter(date)
        }
    }

    /// Why these hours don't add up to a complete, verified schedule, or nil when they do.
    private static func scheduleGap(_ cells: ArraySlice<HourCell>) -> String? {
        if !cells.contains(where: { $0.scheduled }) { return "schedule unavailable" }
        if cells.contains(where: { $0.old }) { return "schedule not verified" }
        return cells.contains { !$0.scheduled } ? "schedule incomplete" : nil
    }

    /// Today's daily figure includes hours already gone, so today only the hours left count.
    func dayOdds(_ date: String, now: Date) -> Odds? {
        let fc = outlook(now: now).first { $0.date == date }, today = date == Dates.add(0, to: now), first = today ? Dates.hour(now) : 0
        let ps = (fc?.hourlyP ?? []).dropFirst(first).compactMap { $0 }, day = today ? nil : fc?.pGenerate
        return day == nil && ps.isEmpty ? nil : Odds(p: day, top: ps.max(), part: !ps.isEmpty && ps.count < 24 - first, from: forecastAge(now: now).from)
    }

    /// "Tomorrow: schedule unavailable; forecast generation probability 20%", or empty when that day has a complete, verified schedule.
    func dayGap(_ date: String, now: Date = Dates.now()) -> String {
        guard let why = Self.scheduleGap(dayHours(date, now: now)[(date == Dates.add(0, to: now) ? Dates.hour(now) : 0)...]) else { return "" }
        return "\(Dates.dayLabel(date, now: now)): \(why); \(dayOdds(date, now: now)?.text ?? "forecast unavailable")"
    }

    /// When SWPA's schedule for a day was last checked, or nil when no schedule is posted for that day.
    func scheduleCheck(_ date: String, now: Date = Dates.now()) -> (old: Bool, text: String)? {
        guard let d = schedule.first(where: { $0.date == date }), d.isPosted else { return nil }
        let at = d.checked.flatMap(Dates.time).map { Dates.clock($0, now: now) } ?? "unknown"
        return d.isVerified(now: now) ? (false, "Checked with SWPA: \(at)")
            : (true, "Previously published schedule — verification unavailable. Last verified: \(at).")
    }

    /// The warning for today's and tomorrow's schedule when SWPA could not be rechecked, or empty.
    func oldScheduleNote(now: Date = Dates.now()) -> String {
        let old = [0, 1].compactMap { n -> (String, String)? in
            let d = Dates.add(n, to: now)
            return scheduleCheck(d, now: now).flatMap { $0.old ? (Dates.dayLabel(d, now: now), $0.text) : nil }
        }
        if old.count == 2 && old[0].1 == old[1].1 { return old[0].1 }
        return old.map { "\($0.0): \($0.1)" }.joined(separator: " ")
    }

    /// When the readings were measured. This is never the time the feed was published. Empty when there is no reading.
    func observedText(now: Date = Dates.now()) -> String {
        guard let o = observed(now: now) else { return "" }
        let h = o.minutes / 60
        return o.late ? "Data delayed · observed at \(Dates.clock(o.end, now: now)) (\(h < 48 ? "\(h) hours ago" : "\(h / 24) days ago"))"
                      : "Observed: \(Dates.clock(o.end, now: now)) · \(o.minutes) min ago"
    }

    /// "Later today" that rests on a forecast more than 3 hours old.
    func laterIsOldForecast(now: Date = Dates.now()) -> Bool { genStatus(now: now) == .soon && nextGeneration(now: now).window?.from != nil }

    /// What a reader must know beside the status, or empty.
    func caution(now: Date = Dates.now()) -> String {
        switch genStatus(now: now) {
        case .unknown: return Self.unknownNote
        case .delayed: return "These are the last readings received. \(Self.unknownNote)"
        case .release: return "Water is being released without generation."
        case .ran:
            return "Generation was scheduled after the last reading, so the water may be up."
                + (ranSince(now: now).contains { $0.old } ? " The schedule has not been verified." : "")
        case .due, .soon:
            let next = dayHours(Dates.add(0, to: now), now: now)[Dates.hour(now)...].first { $0.on }
            let from = forecastAge(now: now).from.map { "delayed forecast from \($0)" } ?? "forecast"
            return "No generation in the last hour observed."
                + (next?.scheduled != true ? " Later today is our \(from), not a confirmed schedule." : next?.old == true ? " The schedule has not been verified." : "")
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
        let cell = dayHours(Dates.day.string(from: now), now: now)[Dates.hour(now)]
        if st == .low && cell.on && cell.scheduled { return false } // a scheduled run is starting up: the water is about to rise
        return current.releaseCfs.map { $0 < (dam.unitCfs ?? 3000) / 2 }
    }

    /// What the two-day strip can't show as bars: missing hours, days without a confirmed schedule, and an old schedule.
    func stripNotes(now: Date = Dates.now()) -> [String] {
        let days = [("today", 0), ("tomorrow", 1)].map { name, n -> (name: String, date: String, cells: [HourCell], gap: String?) in
            let d = Dates.add(n, to: now), gap = dayGap(d, now: now)
            return (name, d, dayHours(d, now: now), gap.contains("probability") ? gap : nil)
        }
        let none = days.filter { $0.gap == nil && $0.cells.allSatisfy { $0.unknown } }.map(\.name)
        let some = days.filter { d in d.cells.contains { $0.unknown } && !d.cells.allSatisfy { $0.unknown } }.map(\.name)
        let next = nextGeneration(now: now), said = next.window == nil ? next.open.first?.date : nil // the "Next" line beside this chart already says it
        var out: [String] = []
        if !none.isEmpty { out.append("Schedule and forecast unavailable for \(none.joined(separator: " or ")).") }
        if !some.isEmpty { out.append("Some hours of the schedule or forecast are missing for \(some.joined(separator: " or ")).") }
        for d in days {
            let ahead = d.cells[(d.name == "today" ? Dates.hour(now) : 0)...]
            if let gap = d.gap, d.date != said, ahead.contains(where: { $0.chance || $0.unknown }) { out.append(gap + ".") }
        }
        // Bars that come from an old forecast say so, unless the "Next" line or a note above already does.
        let ahead = days[0].cells[Dates.hour(now)...] + days[1].cells, told = (out + [next.summary(now: now)]).contains { $0.contains("delayed forecast") }
        if !told, let note = forecastAge(now: now).note, ahead.contains(where: { !$0.scheduled && !$0.unknown }) { out.append(note) }
        let old = oldScheduleNote(now: now)
        return old.isEmpty ? out : out + [old]
    }

    /// SWPA's hours for a day, or nil when none are posted. Single hours can still be nil.
    func scheduledMw(_ date: String) -> [Double?]? { schedule.first { $0.date == date }.flatMap { $0.isPosted ? $0.scheduledMw : nil } }

    /// The last 48 hours, with hours the feed doesn't have kept as gaps, so 40 readings are never "the last 48 hours". The Corps
    /// posts an hour or two late, so they end at the newest reading, until that is late itself: then they end at the last full
    /// hour, and the hours since that reading are gaps too.
    func last48(now: Date = Dates.now()) -> [HourObs] {
        let got = hours.suffix(48)
        guard var end = got.last?.start else { return [] }
        if now.timeIntervalSince(end) > Double(60 + FeedCheck.lateMinutes) * 60 {
            end = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600 - 3600)
        }
        let known = Dictionary(got.map { ($0.start, $0) }, uniquingKeysWith: { $1 })
        return (0..<48).map { n in
            let t = end.addingTimeInterval(Double(n - 47) * 3600)
            return known[t] ?? HourObs(start: t)
        }
    }

    /// The lake and tailwater level as far as they may be shown now. `lakeNote` says when a late lake level was measured,
    /// `lakeSeen` and `tailwaterSeen` when any level was.
    struct Levels { var lake, vsFull, tailwater: Double?, lakeNote = "", lakeSeen = "", tailwaterSeen = "" }

    /// Each level's age is measured against the clock, on its own, whatever the age of the generation reading beside it. A tailwater
    /// level more than 3 hours old, or one that nothing dates, is unknown. The lake moves slowly: after 3 hours it is only shown
    /// with its time, and after a day it is unknown too. Same rule as `levels` in check.js.
    func levels(now: Date = Dates.now()) -> Levels {
        func at(_ s: String?, hours: Double) -> Date? { s.flatMap(Dates.time).flatMap { (-300...hours * 3600).contains(now.timeIntervalSince($0)) ? $0 : nil } }
        var v = Levels()
        if let lake = current.lastLake, let t = at(current.lakeAt, hours: 24) {
            let seen = GaugeSeen(t, now: now)
            v.lake = lake
            v.vsFull = current.lastLakeVsFull
            v.lakeSeen = seen.text
            if seen.late { v.lakeNote = seen.text }
        }
        if let level = current.lastTailwater, let t = at(current.tailwaterAt, hours: Double(FeedCheck.lateMinutes) / 60) {
            v.tailwater = level
            v.tailwaterSeen = GaugeSeen(t, now: now).text
        }
        return v
    }

    /// The reading to save with a pin: none when it is unknown or old.
    func readingForPin(now: Date = Dates.now()) -> Current? {
        let st = genStatus(now: now)
        return st == .unknown || st == .delayed ? nil : current
    }

    /// One line for a forecast day. The posted schedule outranks our forecast, and low odds, or no hour picked out by the
    /// forecast, never read as a quiet day.
    func outlookLine(_ d: ForecastDay, now: Date = Dates.now()) -> String {
        let cells = dayHours(d.date, now: now), unsure = cells.contains { $0.old } ? " (not verified)" : ""
        func say(_ l: [Int]) -> String { let n = l.max() ?? 0; return n == 0 ? "" : " \(l.contains { $0 != n } ? "up to " : "")\(NextGen.units(n))" }
        let run = cells.indices.filter { cells[$0].scheduled && cells[$0].on }
        if !run.isEmpty { return "Scheduled\(say(run.map { cells[$0].units ?? 0 })), \(NextGen.stretches(run))\(unsure)" }
        if cells.contains(where: { $0.low }) { return "Low output scheduled\(unsure)" }
        if unsure.isEmpty && cells.allSatisfy({ $0.scheduled }) { return "No generation scheduled" }
        let on = d.likelyUnits.indices.filter { (d.likelyUnits[$0] ?? 0) > 0 }
        if !on.isEmpty { return "Likely\(say(on.map { Int(d.likelyUnits[$0]!.rounded()) })), \(NextGen.stretches(on))" }
        guard let p = d.pGenerate else { return "Forecast unavailable" }
        let high = Odds.topHour(p, d.hourlyP.compactMap { $0 }.max())
        return (p >= 0.5 ? "Generation likely · no" : p >= 0.2 ? "Possible generation · no" : "No") + " confirmed schedule"
            + (high.isEmpty ? "" : " · \(high)") + (d.hourlyP.contains { $0 == nil } ? " · hourly forecast incomplete" : "")
    }

    /// The feed with any SWPA page that was read after the feed last checked its schedule. A page replaces the whole day it
    /// is dated for. `checked` = when each date's page was last read.
    func withSchedule(_ pages: [String: [Int?]], checked: [String: Date]) -> DamFeed {
        var f = self
        for (date, page) in pages where page.count == 24 {
            let mw = page.map { v in v.flatMap { $0 >= 0 ? Double($0) : nil } }
            if mw.allSatisfy({ $0 == nil }) { continue } // a page with no readable hour says nothing about the day
            let at = checked[date], stamp = at.map(Dates.iso.string(from:))
            if let i = f.schedule.firstIndex(where: { $0.date == date }) {
                if f.schedule[i].isPosted, let have = f.schedule[i].checked.flatMap(Dates.time), at.map({ $0 < have }) ?? true { continue }
                f.schedule[i].scheduledMw = mw
                f.schedule[i].checked = stamp
            } else { f.schedule.append(ScheduleDay(date: date, scheduledMw: mw, actualMwh: Array(repeating: nil, count: 24), versions: nil, checked: stamp)) }
        }
        f.schedule.sort { $0.date < $1.date }
        return f
    }
}
