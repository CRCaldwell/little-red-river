import SwiftUI
import Charts

enum DamTab: String, CaseIterable, Identifiable {
    case now = "Now", schedule = "Schedule", forecast = "Forecast", lake = "Lake", data = "Data", report = "River Report", regulations = "Regulations", maps = "Maps", research = "Research"
    var id: String { rawValue }
}

struct DamView: View {
    @Environment(FeedStore.self) private var store
    let damId: String
    let title: String
    @State private var tab: DamTab = .now
    /// River shown on the Fishing and Research tabs (any of the four tailwaters); defaults to this dam.
    @State private var river = ""

    private var riverBinding: Binding<String> {
        Binding(get: { river.isEmpty ? damId : river }, set: { river = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            // Seven tabs don't fit a segmented control on a phone, so use a scrolling row of chips.
            // Keeps the selected tab in view, also when another screen switches tabs
            // (e.g. tapping the river strip jumps to Maps).
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(DamTab.allCases) { t in
                            Button { tab = t } label: {
                                Text(t.rawValue).font(.subheadline.weight(tab == t ? .semibold : .regular))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(tab == t ? Theme.water : Theme.card, in: Capsule())
                                    .foregroundStyle(tab == t ? Color.black : Color.white)
                            }
                            .buttonStyle(.plain)
                            .id(t)
                        }
                    }
                    .padding(.horizontal)
                }
                .onChange(of: tab) { _, t in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(t, anchor: .center) }
                }
                .onAppear { proxy.scrollTo(tab, anchor: .center) }
            }
            .padding(.top, 8)

            if let feed = store.feeds[damId] {
                ScrollView {
                    Group {
                        switch tab {
                        case .now:
                            VStack(spacing: 16) {
                                if let map = RiverMap.load(damId) {
                                    Button { tab = .maps } label: { RiverStrip(map: map, status: feed.genStatus) }
                                        .buttonStyle(.plain)
                                }
                                NowView(feed: feed, damId: damId)
                            }
                        case .schedule: ScheduleView(feed: feed, damId: damId)
                        case .forecast: ForecastView(feed: feed, damId: damId)
                        case .report: FliesView(feed: feed, river: riverBinding)
                        case .regulations: RegulationsView(feed: feed, river: riverBinding)
                        case .maps: RiverMapView(river: riverBinding)
                        case .research: ResearchView(feed: feed, river: riverBinding)
                        case .lake: LakeView(feed: feed, damId: damId)
                        case .data: DataView(feed: feed, damId: damId)
                        }
                    }
                    .padding()
                }
                .refreshable { await store.refresh(dam: damId) }
            } else {
                Spacer()
                ProgressView("Loading \(title)…")
                Spacer()
            }
        }
        .background(Theme.bg)
        .task { await store.loadFishing(); await store.loadGuides() }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - Now

struct NowView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String

    var body: some View {
        let c = feed.current
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                StatusPill(generating: (c.genMwh ?? 0) >= 10)
                Spacer()
                Text(asOf).font(.footnote).foregroundStyle(Theme.muted)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                StatCard(label: "Generation", value: c.genMwh.map { "\(Int($0.rounded()))" } ?? "–", unit: "MWh")
                StatCard(label: "Units running", value: c.unitsEquiv.map { String(format: "%.2f", $0) } ?? "–",
                         unit: "of \(feed.dam.units)")
                StatCard(label: "Turbine", value: c.turbineCfs.map { Int($0).formatted() } ?? "–", unit: "cfs")
                StatCard(label: "Spillway", value: c.spillCfs.map { Int($0).formatted() } ?? "–", unit: "cfs")
                StatCard(label: "Lake level", value: c.lakeFt.map { String(format: "%.2f", $0) } ?? "–", unit: "ft",
                         note: c.lakeVsTopConservationFt.map { String(format: "%+.1f ft vs. full pool", $0) })
                StatCard(label: "Tailwater", value: c.tailwaterFt.map { String(format: "%.2f", $0) } ?? "–", unit: "ft")
            }
            NextHoursStrip(feed: feed, damId: damId)
            Text("Last 48 hours").font(.headline)
            GenChart(hours: Array(feed.hours.suffix(48)))
                .frame(height: 180)
            Text("Generation is metered hourly by the Corps and usually posts about an hour late.")
                .font(.footnote).foregroundStyle(Theme.muted)
        }
    }

    private var asOf: String {
        guard let s = feed.current.hourStart, let d = Dates.iso.date(from: s) else { return "" }
        let end = d.addingTimeInterval(3600)
        return "Hour ending \(end.formatted(date: .abbreviated, time: .shortened))"
    }
}

struct StatCard: View {
    let label: String
    let value: String
    let unit: String
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title.monospacedDigit().bold()).minimumScaleFactor(0.6).lineLimit(1)
                Text(unit).font(.caption).foregroundStyle(Theme.muted)
            }
            if let note { Text(note).font(.caption2).foregroundStyle(Theme.muted) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The rest of today, hour by hour: SWPA's schedule if posted, otherwise the model's odds.
struct NextHoursStrip: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String

    var body: some View {
        let today = Dates.todayString()
        let now = Dates.currentHour()
        let sched = store.schedule(dam: damId, date: today)
        let fc = feed.forecast.first(where: { $0.date == today })
        VStack(alignment: .leading, spacing: 8) {
            Text(sched != nil ? "Rest of today (SWPA schedule)" : "Rest of today (forecast odds)").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(now..<24, id: \.self) { h in
                        VStack(spacing: 4) {
                            if let s = sched {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(s[h] > 0 ? Theme.gen : Theme.calm.opacity(0.5))
                                    .frame(width: 30, height: 30)
                                    .overlay(Text(s[h] > 0 ? "\(s[h])" : "").font(.caption2.bold()))
                            } else if let p = fc?.hourlyP[h] {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Theme.risk(p))
                                    .frame(width: 30, height: 30)
                                    .overlay(Text("\(Int((p * 100).rounded()))").font(.caption2.bold()))
                            }
                            Text(Dates.hourLabel(h)).font(.system(size: 9)).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            Text(sched != nil ? "Numbers are scheduled MW. SWPA often shifts or trims these; check Schedule for how recent days actually went."
                              : "Numbers are the % chance of generation in that hour.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

struct GenChart: View {
    let hours: [HourObs]
    var body: some View {
        Chart(hours) { h in
            BarMark(x: .value("Hour", h.start, unit: .hour), y: .value("MWh", h.genMwh ?? 0))
                .foregroundStyle(Theme.gen)
        }
        .chartYAxisLabel("MWh")
    }
}
