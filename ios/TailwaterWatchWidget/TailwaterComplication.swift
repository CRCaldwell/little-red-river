import SwiftUI
import WidgetKit

struct GenEntry: TimelineEntry {
    let date: Date
    let generating: Bool?
    let releaseCfs: Double?
    let next: GenWindow?
}

struct GenProvider: TimelineProvider {
    func placeholder(in context: Context) -> GenEntry {
        GenEntry(date: .now, generating: false, releaseCfs: 20,
                 next: GenWindow(date: Dates.todayString(), startHour: 14, endHour: 18, scheduled: true, probability: nil))
    }

    func getSnapshot(in context: Context, completion: @escaping (GenEntry) -> Void) {
        Task { completion(await load() ?? placeholder(in: context)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GenEntry>) -> Void) {
        Task {
            let e = await load() ?? GenEntry(date: .now, generating: nil, releaseCfs: nil, next: nil)
            completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(30 * 60))))
        }
    }

    private func load() async -> GenEntry? {
        var req = URLRequest(url: Config.feedBase.appendingPathComponent("greers_ferry.json"))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? d.decode(DamFeed.self, from: data) else { return nil }
        let f = await CorpsLive.freshen(decoded)
        return GenEntry(date: .now, generating: f.isGenerating, releaseCfs: f.current.releaseCfs, next: f.nextGeneration())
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
            Text("Little Red \(status)" + (entry.next.map { " · \($0.summary())" } ?? ""))
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    if let map = RiverMap.load("greers_ferry") {
                        RiverOutline(map: map, lineWidth: 1, showDam: false).frame(width: 34, height: 16).widgetAccentable()
                    }
                    Text("Little Red").font(.headline)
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
        StaticConfiguration(kind: "TailwaterGeneration", provider: GenProvider()) { entry in
            ComplicationView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Little Red generation")
        .description("Whether Greers Ferry is generating and the next generation window.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
