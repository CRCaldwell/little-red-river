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

struct GenEntry: TimelineEntry {
    let face: WatchFace
    var date: Date { face.date }
}

struct GenProvider: AppIntentTimelineProvider {
    /// Also what the face gallery shows: a river we know nothing about, never example readings.
    func placeholder(in context: Context) -> GenEntry { GenEntry(face: WatchFace(date: .now, damId: WatchRiver.defaultId)) }

    func snapshot(for configuration: RiverConfigIntent, in context: Context) async -> GenEntry {
        let id = configuration.river.rawValue
        return GenEntry(face: WatchFace.timeline(await load(id), damId: id, now: .now)[0])
    }

    func timeline(for configuration: RiverConfigIntent, in context: Context) async -> Timeline<GenEntry> {
        let id = configuration.river.rawValue, now = Date()
        let entries = WatchFace.timeline(await load(id), damId: id, now: now).map { GenEntry(face: $0) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60)))
    }

    /// watchOS lists one complication per river in the face editor.
    func recommendations() -> [AppIntentRecommendation<RiverConfigIntent>] {
        RiverChoice.allCases.map {
            // A plain string: WidgetKit stops the app on a text with a value filled in.
            let name: String = WatchRiver.title($0.rawValue) + " generation"
            return AppIntentRecommendation(intent: RiverConfigIntent(river: $0), description: name)
        }
    }

    private func load(_ damId: String) async -> DamFeed? {
        let req = URLRequest(url: Config.feedBase.appendingPathComponent("\(damId).json"), cachePolicy: .reloadIgnoringLocalCacheData)
        let saved = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        guard let f = await WatchFace.feed(damId, folder: saved, download: { try await URLSession.shared.data(for: req).0 }) else { return nil }
        return await CorpsLive.fresher(than: f).map { CorpsLive.merged(f, live: $0) } ?? f
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let face: WatchFace

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "water.waves").font(.caption)
                Text(face.word).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
            }
            .foregroundStyle(face.status.color)
            .widgetAccentable()
            .accessibilityLabel(face.line + (face.nextStart.map { ", next \($0)" } ?? ""))
        case .accessoryCorner:
            Image(systemName: "water.waves").foregroundStyle(face.status.color)
                .widgetLabel(face.line + (face.nextStart.map { " · next \($0)" } ?? ""))
        case .accessoryInline:
            Text("\(WatchRiver.title(face.damId)): \(face.line)" + (face.nextStart.map { " · next \($0)" } ?? ""))
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    if let map = RiverMap.load(face.damId) {
                        RiverOutline(map: map, lineWidth: 1, showDam: false).frame(width: 34, height: 16).widgetAccentable()
                    }
                    Text(WatchRiver.title(face.damId)).font(.headline)
                    Spacer()
                }
                Text(face.line + (face.releaseCfs.map { " · \(Dates.whole($0)) cfs" } ?? "")).font(.caption).foregroundStyle(face.status.color)
                Text(face.next.map { "Next: \($0)" } ?? "Schedule unavailable").font(.caption)
            }
        }
    }
}

@main
struct TailwaterComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TailwaterGeneration", intent: RiverConfigIntent.self, provider: GenProvider()) { entry in
            ComplicationView(face: entry.face)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "tailwater://river/\(entry.face.damId)"))
        }
        .configurationDisplayName("River generation")
        .description("Whether a dam is generating and its next generation window.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
