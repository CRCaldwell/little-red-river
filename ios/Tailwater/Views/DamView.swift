import SwiftUI
import Charts

enum DamTab: String, CaseIterable, Identifiable {
    case now = "Now", weather = "Weather", schedule = "Schedule", forecast = "Generation", lake = "Lake", data = "Data", report = "River Report", regulations = "Regulations", maps = "Maps", research = "Research"
    var id: String { rawValue }
}

struct DamView: View {
    @Environment(FeedStore.self) private var store
    let damId: String
    let title: String
    @State private var tab: DamTab = .now
    /// River shown on the Fishing and Research tabs (any of the four tailwaters); defaults to this dam.
    @State private var river = ""
    /// Width of this screen's content area. Narrow (folded Duo, split view): the tab row stops at the same
    /// edge as the cards, so the floating back button in the side column never covers a tab.
    @State private var contentWidth: CGFloat = 1000

    private var riverBinding: Binding<String> {
        Binding(get: { river.isEmpty ? damId : river }, set: { river = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            RiverHero(damId: damId, feed: store.feeds[damId]) { tab = .maps }
                .padding(.horizontal).padding(.top, 8)
                #if os(iOS)
                // The Apple Watch follows the river last opened here.
                .onAppear { RiverSync.shared.phoneOpened(damId) }
                #endif
            // Seven tabs don't fit a segmented control on a phone, so use a scrolling row of chips.
            // Keeps the selected tab in view, also when another screen switches tabs
            // (e.g. tapping the river strip jumps to Maps).
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(DamTab.allCases) { t in
                            Button { tab = t } label: {
                                Text(t.rawValue).font(.system(.subheadline, design: .rounded).weight(tab == t ? .semibold : .medium))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(tab == t ? AnyShapeStyle(LinearGradient(colors: [RiverPalette.lakeEdge, Theme.water], startPoint: .top, endPoint: .bottom))
                                                         : AnyShapeStyle(Color.white.opacity(0.06)), in: Capsule())
                                    .overlay(Capsule().stroke(.white.opacity(tab == t ? 0 : 0.08), lineWidth: 1))
                                    .foregroundStyle(tab == t ? Color.black : Color.white.opacity(0.85))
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
                .clipped(contentWidth < 600)
            }
            .padding(.top, 8)

            if let feed = store.feeds[damId] {
                ScrollView {
                    Group {
                        switch tab {
                        case .now:
                            NowView(feed: feed, damId: damId)
                        case .weather: WeatherView(damId: damId)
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        .task { await store.loadFishing(); await store.loadGuides() }
        .navigationTitle(RiverCard.title(damId, RiverMap.load(damId)?.river))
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
        VStack(alignment: .leading, spacing: Spacing.m) {
            AlertsBanner(damId: damId)
            // Four across when there's room, then two by two, then one column (folded Duo, split view).
            let cards = statCards(c)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }
                    .frame(minWidth: 352)
                VStack(spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }
            }
            Panel("Today and tomorrow", subtitle: asOf, symbol: "calendar.day.timeline.left") {
                if let w = feed.nextGeneration(liveToday: store.schedule(dam: damId, date: Dates.todayString())) {
                    Text("Next: \(w.summary())").font(.system(.headline, design: .rounded))
                }
                TwoDayStrip(feed: feed, todaySchedule: store.schedule(dam: damId, date: Dates.todayString()),
                            barHeight: 54, showLabels: true)
                Text("SWPA often adjusts its schedule. The Schedule tab compares recent plans with actual releases.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Spacing.m) {
                    lastHours.frame(minWidth: 560)
                    VStack(spacing: Spacing.m) { outlook; fishing }.frame(width: 340)
                }
                VStack(spacing: Spacing.m) { lastHours; outlook; fishing }
            }
            WaterTempPanel(damId: damId)
        }
    }

    private var lastHours: some View {
        Panel("Last 48 hours", subtitle: "Generation, MWh per hour", symbol: "bolt.fill") {
            GenChart(hours: Array(feed.hours.suffix(48)), fullLoadMwh: feed.dam.unitMw * Double(feed.dam.units))
                .frame(minHeight: 200)
            Text("Metered hourly by the Corps. Readings usually post about an hour late.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    /// The next few days at a glance from the forecast.
    private var outlook: some View {
        Panel("Next few days", symbol: "sun.haze.fill") {
            ForEach(feed.forecast.prefix(4)) { d in
                HStack(spacing: 10) {
                    Text(dayLabel(d.date)).font(.system(.subheadline, design: .rounded).weight(.semibold)).frame(width: 64, alignment: .leading)
                    Capsule().fill(Theme.risk(d.pGenerate)).frame(width: 8, height: 8)
                    Text(outlookLine(d)).font(.system(.subheadline, design: .rounded)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(Int((d.pGenerate * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
            }
            Text("Chance of generation, from our generation outlook.").font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var fishing: some View {
        Panel("On the water", symbol: "figure.fishing") {
            if let (heading, flies) = RiverCard(id: damId, feed: feed, schedule: nil).flyPicks(feed, feed.genStatus) {
                Text(heading).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
                Text(flies).font(.system(.callout, design: .rounded))
            }
            if let n = feed.riverReport?.newest, let src = n.source {
                Label("Latest: \(src)\(n.latestDate.map { ", " + dayLabel($0) } ?? "")", systemImage: "doc.text")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private func dayLabel(_ date: String) -> String {
        if date == Dates.todayString() { return "Today" }
        guard let d = Dates.day.date(from: date) else { return date }
        if Dates.calendar.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func outlookLine(_ d: ForecastDay) -> String {
        if let w = d.genWindow, (d.unitHours ?? 0) > 0 {
            return "Likely \(w.maxUnits) unit\(w.maxUnits == 1 ? "" : "s"), \(Dates.hourLabel(w.startHour))–\(Dates.hourLabel(w.endHour % 24))"
        }
        if d.likelyUnits != nil { return "Likely no generation" }
        return d.pGenerate >= 0.5 ? "Generation likely" : d.pGenerate >= 0.2 ? "Possible generation" : "Likely calm"
    }

    private func statCards(_ c: Current) -> [StatCard] {
        [StatCard(label: "Release", value: c.releaseCfs.map { Int($0).formatted() } ?? "–", unit: "cfs", symbol: "water.waves",
                 note: "Turbine \(c.turbineCfs.map { Int($0).formatted() } ?? "–") · spill \(c.spillCfs.map { Int($0).formatted() } ?? "–")"),
         StatCard(label: "Units running", value: c.unitsEquiv.map { String(format: "%.1f", $0) } ?? "–", unit: "of \(feed.dam.units)",
                 symbol: "bolt.fill", note: c.genMwh.map { "\(Int($0.rounded())) MWh this hour" }),
         StatCard(label: "Lake level", value: c.lakeFt.map { String(format: "%.2f", $0) } ?? "–", unit: "ft", symbol: "drop.fill",
                 note: c.lakeVsTopConservationFt.map { String(format: "%+.1f ft vs. full pool", $0) }),
         StatCard(label: "Tailwater", value: c.tailwaterFt.map { String(format: "%.2f", $0) } ?? "–", unit: "ft", symbol: "ruler",
                 note: "Stage below the dam")]
    }

    private var asOf: String {
        guard let s = feed.current.hourStart, let d = Dates.iso.date(from: s) else { return "" }
        let end = d.addingTimeInterval(3600)
        let src = feed.current.liveFromCorps == true ? " · read directly from the Corps (our feed is behind)" : ""
        return "Readings for the hour ending \(end.formatted(date: .abbreviated, time: .shortened))\(src)"
    }
}

struct StatCard: View {
    let label: String
    let value: String
    let unit: String
    var symbol: String? = nil
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).foregroundStyle(RiverPalette.lakeEdge) }
                Text(label.uppercased()).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(unit).font(.callout).foregroundStyle(Theme.muted)
            }
            if let note { Text(note).font(.caption).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(16)
        .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.11, green: 0.15, blue: 0.20), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.06), lineWidth: 1))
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
            Text(sched != nil ? "Figures are scheduled megawatts. SWPA often adjusts its schedule. The Schedule tab compares recent plans with actual releases."
                              : "Numbers are the % chance of generation in that hour.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

struct GenChart: View {
    let hours: [HourObs]
    /// All units at full load. Keeps the y-axis (and its labels) on a real scale when every hour is zero.
    var fullLoadMwh: Double? = nil
    @State private var width: CGFloat = 600

    private var anyGeneration: Bool { hours.contains { ($0.genMwh ?? 0) > 0 } }

    private var chart: some View {
        // About 75 pt per label ("Sat 4 PM"): every 6 h when wide, every 12 h when narrow (folded Duo, split view).
        let stride = width >= 600 ? 6 : 12
        return Chart(hours) { h in
            BarMark(x: .value("Hour", h.start, unit: .hour), y: .value("MWh", h.genMwh ?? 0))
                .foregroundStyle(LinearGradient(colors: [Theme.gen, Theme.gen.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .cornerRadius(2)
        }
        .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(.white.opacity(0.08)); AxisValueLabel() } }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: stride)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.05))
                AxisValueLabel(format: .dateTime.weekday(.abbreviated).hour(), collisionResolution: .greedy)
            }
        }
    }

    var body: some View {
        // Keep the auto scale when there's generation; with none, anchor the y-axis at full load so it still has labels.
        Group {
            if anyGeneration { chart } else { chart.chartYScale(domain: 0...max(fullLoadMwh ?? 0, 10)) }
        }
        .overlay {
            // An empty plot reads as broken; say plainly that the river was calm.
            if hours.contains(where: { $0.genMwh != nil }) && !anyGeneration {
                Label("No generation in the last 48 hours", systemImage: "moon.zzz")
                    .font(.system(.subheadline, design: .rounded).weight(.medium))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.25), in: Capsule())
                    .padding(.bottom, 24)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private extension View {
    /// Clips only when asked, so wide layouts keep their look.
    @ViewBuilder func clipped(_ on: Bool) -> some View {
        if on { self.clipped() } else { self }
    }
}
