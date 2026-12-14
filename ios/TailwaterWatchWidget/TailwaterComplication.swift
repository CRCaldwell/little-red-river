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
    let date: Date
    var damId = WatchRiver.defaultId
    let generating: Bool?
    let releaseCfs: Double?
    let next: GenWindow?
}

struct GenProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GenEntry {
        GenEntry(date: .now, generating: false, releaseCfs: 20,
                 next: GenWindow(date: Dates.todayString(), startHour: 14, endHour: 18, scheduled: true, probability: nil))
    }

    func snapshot(for configuration: RiverConfigIntent, in context: Context) async -> GenEntry {
        await load(configuration.river.rawValue) ?? placeholder(in: context)
    }

    func timeline(for configuration: RiverConfigIntent, in context: Context) async -> Timeline<GenEntry> {
        let id = configuration.river.rawValue
        let e = await load(id) ?? GenEntry(date: .now, damId: id, generating: nil, releaseCfs: nil, next: nil)
        return Timeline(entries: [e], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    /// watchOS lists one complication per river in the face editor.
    func recommendations() -> [AppIntentRecommendation<RiverConfigIntent>] {
        RiverChoice.allCases.map {
            AppIntentRecommendation(intent: RiverConfigIntent(river: $0), description: "\(WatchRiver.title($0.rawValue)) generation")
        }
    }

    private func load(_ damId: String) async -> GenEntry? {
        var req = URLRequest(url: Config.feedBase.appendingPathComponent("\(damId).json"))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? d.decode(DamFeed.self, from: data) else { return nil }
        let f = await CorpsLive.freshen(decoded)
        return GenEntry(date: .now, damId: damId, generating: f.isGenerating, releaseCfs: f.current.releaseCfs, next: f.nextGeneration())
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GenEntry

    private var status: String {
        switch entry.generating { case true?: "ON"; case false?: "OFF"; default: "--" }
    }
    private var tint: Color {
        switch entry.generating {
        case true?: RiverPalette.statusOn
        case false?: RiverPalette.statusOff
        default: .gray
        }
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "water.waves").font(.caption)
                Text(status).font(.headline)
            }
            .foregroundStyle(tint)
            .widgetAccentable()
        case .accessoryCorner:
            Image(systemName: "water.waves").foregroundStyle(tint)
                .widgetLabel(status + (entry.next.map { " · next \($0.hoursLabel)" } ?? ""))
        case .accessoryInline:
            Text("\(WatchRiver.title(entry.damId)) \(status)" + (entry.next.map { " · \($0.summary())" } ?? ""))
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    if let map = RiverMap.load(entry.damId) {
                        RiverOutline(map: map, lineWidth: 1, showDam: false).frame(width: 34, height: 16).widgetAccentable()
                    }
                    Text(WatchRiver.title(entry.damId)).font(.headline)
                    Spacer()
                    Text(status).font(.headline).foregroundStyle(tint)
                }
                if let cfs = entry.releaseCfs { Text("\(Int(cfs)) cfs release").font(.caption) }
                Text(entry.next.map { "Next: \($0.summary())" } ?? "No generation expected").font(.caption)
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
