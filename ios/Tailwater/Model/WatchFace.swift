import Foundation

/// What a watch face shows from `date` on. Kept apart from WidgetKit so it can be tested.
struct WatchFace: Equatable {
    let date: Date
    let damId: String
    var status = GenStatus.unknown
    var releaseCfs: Double?
    /// "5h" or "3d", only for a reading that is too old to trust.
    var age: String?
    /// The next generation in words, and just its start, marked when it is our forecast or an old
    /// schedule ("Tomorrow 6am (forecast)"). Nil when we have no feed, or no window.
    var next: String?
    var nextStart: String?
    /// "Later today" that rests on a forecast more than 3 hours old.
    var doubtful = false

    /// A river we know nothing about.
    init(date: Date, damId: String) { self.date = date; self.damId = damId }

    init(date: Date, feed f: DamFeed) {
        self.init(date: date, damId: f.dam.id)
        status = f.genStatus(now: date)
        // An old or missing reading's flow is not shown: the face has no room to say how old it is.
        releaseCfs = f.readingForPin(now: date)?.releaseCfs
        if status == .delayed, let o = f.observed(now: date) {
            let h = Int(date.timeIntervalSince(o.end) / 3600)
            age = h < 48 ? "\(h)h" : "\(h / 24)d"
        }
        let n = f.nextGeneration(now: date)
        next = n.summary(now: date)
        nextStart = n.window.map { "\(Dates.dayLabel($0.date, now: date)) \(Dates.hourLabel($0.startHour))" + (!$0.scheduled ? " (\($0.from.map { "delayed forecast from \($0)" } ?? "forecast"))" : $0.old ? " (not verified)" : "") }
        doubtful = f.laterIsOldForecast(now: date)
    }

    /// The newest answer or, when it fails or is damaged, the last good one saved here, which keeps its own time. Nil when
    /// there is neither.
    static func feed(_ damId: String, folder: URL, download: () async throws -> Data) async -> DamFeed? {
        let file = folder.appendingPathComponent("face-\(damId).json")
        let data = try? await download(), new = data.flatMap { try? FeedCheck.parse($0, id: damId) }
        if let data, new != nil, let kept = FeedWhole.save("\(damId).json", data, to: file), let f = try? FeedCheck.parse(kept, id: damId) { return f }
        // Damaged or no answer: the last good one, or, with none saved, what the newest damaged one still holds.
        if let saved = (try? Data(contentsOf: file)).flatMap({ try? FeedCheck.parse($0, id: damId) }) { return saved }
        return new.map { damaged.keep(file.path, $0, made: data.flatMap(FeedWhole.made)) }
    }
    private static let damaged = NewestAnswer<DamFeed>()

    /// The system may not ask again for hours, so the face gets every change in advance: the moment this reading becomes
    /// too old to trust, the moments its forecast or a schedule gets old, and each new hour of the schedule.
    static func timeline(_ feed: DamFeed?, damId: String, now: Date) -> [WatchFace] {
        guard let f = feed else { return [WatchFace(date: now, damId: damId)] }
        let nextHour = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600 + 3600
        var dates = [now] + (0..<12).map { Date(timeIntervalSince1970: nextHour + Double($0) * 3600) }
        if let o = f.observed(now: now), !o.late { dates.append(o.end.addingTimeInterval(Double(FeedCheck.lateMinutes) * 60 + 1)) }
        let late = Double(FeedCheck.lateMinutes) * 60 + 1
        if let made = f.generatedAt.flatMap(Dates.time) { dates += [made.addingTimeInterval(late), made.addingTimeInterval(24 * 3600 + 1)] }
        dates += Set(f.schedule.compactMap { $0.checked.flatMap(Dates.time) }).map { $0.addingTimeInterval(late) }
        return Set(dates).filter { $0 >= now }.sorted().map { WatchFace(date: $0, feed: f) }
    }

    /// The one word that fits a round complication. None of them says the river is off or safe.
    var word: String {
        switch status {
        case .on: return "ON"
        case .low: return "LOW"
        case .release: return "FLOW"
        case .due: return "DUE"
        case .ran: return "RAN?"
        case .soon: return doubtful ? "LATER?" : "LATER"
        case .off: return "NONE"
        case .delayed: return age.map { "\($0) old" } ?? "OLD"
        case .unknown: return "?"
        }
    }
    var line: String {
        switch status {
        case .delayed: return "Delayed" + (age.map { " · \($0) old" } ?? "")
        case .unknown: return "Unavailable"
        case .soon where doubtful: return "Later today?"
        default: return status.short
        }
    }
}
