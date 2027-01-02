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
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        SafetyCard()
                        // The Now tab has its own banner for old and missing readings.
                        if tab != .now && (feed.genStatus(now: store.now).unsure || feed.laterIsOldForecast(now: store.now)) { WarnCard("\(feed.genStatus(now: store.now).label). \(feed.caution(now: store.now))") }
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
                SafetyCard().padding()
                Spacer()
                if store.attempted.contains(damId) {
                    UnsureText("Data unavailable. \(DamFeed.unknownNote)").padding()
                    Button("Try again") { Task { await store.refresh(dam: damId) } }
                } else {
                    ProgressView("Loading \(title)…")
                }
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
            cautionBanner
            // Four across when there's room, then two by two, then one column (folded Duo, split view).
            let cards = statCards(c)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }.fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }
                    .frame(minWidth: 352)
                VStack(spacing: 12) { ForEach(cards.indices, id: \.self) { cards[$0] } }
            }
            Panel("Today and tomorrow", subtitle: asOf, symbol: "calendar.day.timeline.left") {
                Text("Next: \(feed.nextGeneration(now: store.now).summary(now: store.now))").font(.system(.headline, design: .rounded))
                TwoDayStrip(feed: feed, barHeight: 54, showLabels: true)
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
            GenChart(hours: feed.last48(now: store.now), fullLoadMwh: feed.dam.fullLoad)
                .frame(minHeight: 200)
            Text("Metered hourly by the Corps. Readings usually post about an hour late.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    /// The next few days at a glance from the forecast.
    private var outlook: some View {
        Panel("Next few days", symbol: "sun.haze.fill") {
            ForecastNote(made: feed.generatedAt.flatMap(Dates.time), now: store.now)
            ForEach(feed.outlookDays(now: store.now).prefix(4)) { d in
                HStack(spacing: 10) {
                    Text(dayLabel(d.date)).font(.system(.subheadline, design: .rounded).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5).frame(width: 88, alignment: .leading)
                    Capsule().fill(RiverPalette.risk(d.pGenerate)).frame(width: 8, height: 8)
                    Text(feed.outlookLine(d, now: store.now)).font(.system(.subheadline, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(d.pGenerate.map(Dates.percent) ?? "–").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
            }
            if feed.outlookDays(now: store.now).isEmpty { WarnText("Forecast unavailable.") }
            Text("Chance of generation, from our generation outlook.").font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var fishing: some View {
        Panel("On the water", symbol: "figure.fishing") {
            if let (heading, flies) = feed.flyPicks(now: store.now) {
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
        Dates.dayLabel(date, now: store.now)
    }

    private func statCards(_ c: Current) -> [StatCard] {
        let rel = feed.releaseInfo(now: store.now), lv = feed.levels(now: store.now)
        let lake = [lv.vsFull.map { String(format: "%+.1f ft vs. full pool", $0) }, lv.lakeSeen].compactMap { $0 }
        return [StatCard(label: "Release", value: rel.cfs.map(Dates.whole) ?? "–", unit: "cfs", symbol: "water.waves", note: rel.parts),
         StatCard(label: "Units running", value: c.unitsEquiv.map { String(format: "%.1f", $0) } ?? "–", unit: feed.dam.unitsText,
                 symbol: "bolt.fill", note: c.genMwh.map { "\(Dates.whole($0)) MWh in the hour observed" }),
         StatCard(label: "Lake level", value: lv.lake.map { String(format: "%.2f", $0) } ?? "–", unit: "ft", symbol: "drop.fill",
                 note: lv.lake == nil ? "No recent reading" : lake.isEmpty ? nil : lake.joined(separator: " · ")),
         StatCard(label: "Tailwater", value: lv.tailwater.map { String(format: "%.2f", $0) } ?? "–", unit: "ft", symbol: "ruler",
                 note: lv.tailwater == nil ? "No recent reading" : "Stage below the dam · \(lv.tailwaterSeen)")]
    }

    private var asOf: String {
        guard let o = feed.observed(now: store.now) else { return "No reading available" }
        let src = feed.current.liveFromCorps == true ? " · read directly from the Corps (our feed is behind)" : ""
        return "Readings for the hour ending \(Dates.clock(o.end, now: store.now))\(src)"
    }

    /// Why the status needs care, at the top of the screen.
    @ViewBuilder private var cautionBanner: some View {
        let caution = feed.caution(now: store.now)
        if !caution.isEmpty {
            WarnCard("\(feed.genStatus(now: store.now).label). \(caution)")
        }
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
            if let note { Text(note).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .frame(minWidth: 170, idealWidth: 200, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(colors: [Color(red: 0.11, green: 0.15, blue: 0.20), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.06), lineWidth: 1))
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
            if let g = h.genMwh {
                BarMark(x: .value("Hour", h.start, unit: .hour), y: .value("MWh", g))
                    .foregroundStyle(LinearGradient(colors: [Theme.gen, Theme.gen.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                    .cornerRadius(2)
            } else {
                // No reading: a full-height grey block, so a gap never looks like zero.
                RectangleMark(xStart: .value("Hour", h.start), xEnd: .value("Hour", h.start.addingTimeInterval(3600)))
                    .foregroundStyle(RiverPalette.unknown.opacity(0.18))
            }
        }
        .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(.white.opacity(0.08)); AxisValueLabel() } }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: stride)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.05))
                AxisValueLabel(format: Dates.style.weekday(.abbreviated).hour(), collisionResolution: .greedy)
            }
        }
    }

    private var missing: Int { hours.filter { $0.genMwh == nil }.count }

    var body: some View {
        if missing == hours.count {
            WarnText("No generation readings available. This does not mean the dam was off.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                bars
                if missing > 0 { WarnText("\(missing) hour\(missing == 1 ? " has" : "s have") no reading (shown grey).") }
            }
        }
    }

    private var bars: some View {
        // Keep the auto scale when there's generation; with none, anchor the y-axis at full load so it still has labels.
        Group {
            if anyGeneration { chart } else { chart.chartYScale(domain: 0...max(fullLoadMwh ?? 0, 10)) }
        }
        .overlay {
            // An empty plot reads as broken; say plainly that every hour was measured at zero.
            if missing == 0 && !anyGeneration {
                Label("No generation in the last 48 hours", systemImage: "gauge.with.dots.needle.0percent")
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
