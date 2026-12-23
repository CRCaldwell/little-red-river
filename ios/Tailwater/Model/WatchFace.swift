import Foundation

/// What a watch face shows from `date` on. Kept apart from WidgetKit so it can be tested.
struct WatchFace: Equatable {
    let date: Date
    let damId: String
    var status = GenStatus.unknown
    var releaseCfs: Double?
    /// The next generation in words, and just its start ("Tomorrow 6am"). Nil when we have no feed, or no window.
    var next: String?
    var nextStart: String?

    /// A river we know nothing about.
    init(date: Date, damId: String) { self.date = date; self.damId = damId }

    init(date: Date, feed f: DamFeed) {
        self.init(date: date, damId: f.dam.id)
        status = f.genStatus(now: date)
        // An old or missing reading's flow is not shown: the face has no room to say how old it is.
        releaseCfs = f.readingForPin(now: date)?.releaseCfs
        let n = f.nextGeneration(now: date)
        next = n.summary(now: date)
        nextStart = n.window.map { "\(Dates.dayLabel($0.date, now: date)) \(Dates.hourLabel($0.startHour))" }
    }

    /// The system may not ask again for hours, so the face gets every change in advance: the moment this reading becomes
    /// too old to trust, and each new hour of the schedule.
    static func timeline(_ feed: DamFeed?, damId: String, now: Date) -> [WatchFace] {
        guard let f = feed else { return [WatchFace(date: now, damId: damId)] }
        let nextHour = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600 + 3600
        var dates = [now] + (0..<12).map { Date(timeIntervalSince1970: nextHour + Double($0) * 3600) }
        if let o = f.observed(now: now), !o.late { dates.append(o.end.addingTimeInterval(Double(FeedCheck.lateMinutes) * 60 + 1)) }
        return dates.sorted().map { WatchFace(date: $0, feed: f) }
    }

    /// The one word that fits a round complication. None of them says the river is off or safe.
    var word: String {
        switch status {
        case .on: return "ON"
        case .low: return "LOW"
        case .release: return "FLOW"
        case .due: return "DUE"
        case .soon: return "LATER"
        case .off: return "NONE"
        case .delayed: return "OLD"
        case .unknown: return "?"
        }
    }
    var line: String { status == .release ? "Water released" : status.short }
}
