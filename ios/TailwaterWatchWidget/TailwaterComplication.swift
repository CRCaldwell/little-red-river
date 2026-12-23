import SwiftUI
import WidgetKit
import AppIntents

/// The river a complication shows, picked when editing the watch face (one choice per river).
enum RiverChoice: String, AppEnum {
    case greers_ferry, bull_shoals, norfork, beaver

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "River"
    static var caseDisplayRepresentations: [RiverChoice: DisplayRepresentation] = [
        .greers_ferry: "Little Red",
        .bull_shoals: "White River",
        .norfork: "Norfork",
        .beaver: "Beaver",
    ]
}

struct RiverConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "River"
    static var description = IntentDescription("Which river's generation to show.")

    // Little Red by default, so complications already on a face keep showing it.
    @Parameter(title: "River", default: .greers_ferry)
    var river: RiverChoice

    init() {}
    init(river: RiverChoice) { self.river = river }
}

/// What the watch face shows from `date` on. `next` is nil when we have no feed at all.
struct GenEntry: TimelineEntry {
    let date: Date
    var damId = WatchRiver.defaultId
    var status = GenStatus.unknown
    var releaseCfs: Double?
    var next: String?
    var nextHours: String?

    /// A river we know nothing about: also the placeholder, so example readings are never shown as real ones.
    init(date: Date, damId: String = WatchRiver.defaultId) { self.date = date; self.damId = damId }

    init(date: Date, feed f: DamFeed) {
        self.init(date: date, damId: f.dam.id)
        status = f.genStatus(now: date)
        // An old or missing reading's flow is not shown: the face has no room to say how old it is.
        releaseCfs = f.readingForPin(now: date)?.releaseCfs
        let n = f.nextGeneration(now: date)
        next = n.summary(now: date)
        nextHours = n.window.map { "\(Dates.dayLabel($0.date, now: date)) \(Dates.hourLabel($0.startHour))" }
    }
}

struct GenProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GenEntry { GenEntry(date: .now) }

    func snapshot(for configuration: RiverConfigIntent, in context: Context) async -> GenEntry {
        let id = configuration.river.rawValue
        return await load(id).map { GenEntry(date: .now, feed: $0) } ?? GenEntry(date: .now, damId: id)
    }

    func timeline(for configuration: RiverConfigIntent, in context: Context) async -> Timeline<GenEntry> {
        let id = configuration.river.rawValue, now = Date()
        guard let f = await load(id) else {
            return Timeline(entries: [GenEntry(date: now, damId: id)], policy: .after(now.addingTimeInterval(30 * 60)))
        }
        // The system may not ask again for hours, so the face is given every change in advance: the moment this reading
        // becomes too old to trust, and each new hour of the schedule.
        let nextHour = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600 + 3600
        var dates = [now] + (0..<12).map { Date(timeIntervalSince1970: nextHour + Double($0) * 3600) }
        if let o = f.observed(now: now), !o.late { dates.append(o.end.addingTimeInterval(Double(FeedCheck.lateMinutes) * 60 + 1)) }
        return Timeline(entries: dates.sorted().map { GenEntry(date: $0, feed: f) }, policy: .after(now.addingTimeInterval(30 * 60)))
    }

    /// watchOS lists one complication per river in the face editor.
    func recommendations() -> [AppIntentRecommendation<RiverConfigIntent>] {
        RiverChoice.allCases.map {
            AppIntentRecommendation(intent: RiverConfigIntent(river: $0), description: "\(WatchRiver.title($0.rawValue)) generation")
        }
    }

    private func load(_ damId: String) async -> DamFeed? {
        var req = URLRequest(url: Config.feedBase.appendingPathComponent("\(damId).json"))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req), let f = try? FeedCheck.parse(data, id: damId) else { return nil }
        return await CorpsLive.freshen(f)
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GenEntry

    /// The one word that fits a round complication. None of them says the river is off or safe.
    private var word: String {
        switch entry.status {
        case .on: "ON"
        case .low: "LOW"
        case .release: "FLOW"
        case .due: "DUE"
        case .soon: "LATER"
        case .off: "NONE"
        case .delayed: "OLD"
        case .unknown: "?"
        }
    }
    private var line: String { entry.status == .release ? "Water released" : entry.status.short }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "water.waves").font(.caption)
                Text(word).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
            }
            .foregroundStyle(entry.status.color)
            .widgetAccentable()
            .accessibilityLabel(entry.status.label)
        case .accessoryCorner:
            Image(systemName: "water.waves").foregroundStyle(entry.status.color)
                .widgetLabel(line + (entry.nextHours.map { " · next \($0)" } ?? ""))
        case .accessoryInline:
            Text("\(WatchRiver.title(entry.damId)): \(line)" + (entry.nextHours.map { " · next \($0)" } ?? ""))
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    if let map = RiverMap.load(entry.damId) {
                        RiverOutline(map: map, lineWidth: 1, showDam: false).frame(width: 34, height: 16).widgetAccentable()
                    }
                    Text(WatchRiver.title(entry.damId)).font(.headline)
                    Spacer()
                }
                Text(line + (entry.releaseCfs.map { " · \(Dates.whole($0)) cfs" } ?? "")).font(.caption).foregroundStyle(entry.status.color)
                Text(entry.next.map { "Next: \($0)" } ?? "Schedule unavailable").font(.caption)
            }
        }
    }
}

@main
struct TailwaterComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TailwaterGeneration", intent: RiverConfigIntent.self, provider: GenProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "tailwater://river/\(entry.damId)"))
        }
        .configurationDisplayName("River generation")
        .description("Whether a dam is generating and its next generation window.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
