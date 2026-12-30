import SwiftUI

/// Where a home card leads: the full dam screen when there is a live feed, otherwise map/regulations/research.
enum RiverRoute: Hashable {
    case dam(DamSummary)
    case riverOnly(id: String, title: String)
    case troutWater(String)
}

struct DamListView: View {
    @Environment(FeedStore.self) private var store
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width >= 900
                let cols = geo.size.width >= 700 ? 2 : 1
                // Two columns on a mid-size screen (iPad mini, iPhone Duo unfolded): cards are narrower than on a phone.
                let compact = cols == 2 && geo.size.width < 1000
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HomeHeader(showAbout: $showAbout)
                        SafetyCard()
                        if case .failed(let msg) = store.state {
                            Label(msg, systemImage: "wifi.exclamationmark")
                                .font(.footnote).foregroundStyle(Theme.muted)
                        }
                        // Cards never get shorter than their content (build 14 overflowed on iPad landscape).
                        // Grid rows share the tallest card's height, so a row's cards still line up.
                        let cardH: CGFloat = wide ? max(compact ? 320 : 280, (geo.size.height - 430) / 2) : (compact ? 330 : 300)
                        CardGrid(ids: Rivers.fishingIds, columns: cols) { id in
                            NavigationLink(value: route(id)) {
                                RiverCard(id: id, feed: store.feeds[id], compact: compact, artInHeader: cols == 1)
                                    .frame(minHeight: cardH, maxHeight: .infinity, alignment: .top)
                            }
                            .buttonStyle(.plain)
                        }
                        MoreTroutWater(columns: cols)
                        HomeFooter()
                    }
                    .padding(.horizontal, Spacing.l)
                    .padding(.bottom, Spacing.m)
                    .frame(minHeight: geo.size.height, alignment: .top)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationTitle("Arkansas Tailwaters")
            .navigationDestination(for: RiverRoute.self) { r in
                switch r {
                case .dam(let d): DamView(damId: d.id, title: d.name)
                case .riverOnly(let id, let title): RiverOnlyView(id: id, title: title)
                case .troutWater(let id): TroutWaterView(id: id)
                }
            }
            .refreshable { await store.refreshAll() }
            .task { await store.loadFishing() }
            .sheet(isPresented: $showAbout) { AboutView() }
        }
    }

    private func route(_ id: String) -> RiverRoute {
        if let d = store.index?.dams.first(where: { $0.id == id }) { return .dam(d) }
        return .riverOnly(id: id, title: RiverMap.load(id)?.name ?? id)
    }
}

/// Equal-height rows of cards: each card grows to fit its content and matches the tallest card in its row.
struct CardGrid<Card: View>: View {
    let ids: [String]
    let columns: Int
    @ViewBuilder let card: (String) -> Card

    var body: some View {
        let rows = stride(from: 0, to: ids.count, by: max(columns, 1)).map { Array(ids[$0..<min($0 + max(columns, 1), ids.count)]) }
        Grid(horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
            ForEach(rows, id: \.self) { row in
                GridRow(alignment: .top) {
                    ForEach(row, id: \.self) { id in card(id) }
                    // Keep the last row's card at column width when the row isn't full.
                    ForEach(row.count..<max(columns, 1), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.vertical]) }
                }
            }
        }
    }
}

/// Spacing and radius tokens for the home dashboard.
enum Spacing {
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let radius: CGFloat = 22
}

/// Title band: app name, coverage, last update and refresh, over a faint contour texture.
private struct HomeHeader: View {
    @Environment(FeedStore.self) private var store
    @Binding var showAbout: Bool

    var body: some View {
        // Side by side when there's room; on a phone the controls drop below the title so it never wraps mid-word.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 4) {
                    title.fixedSize()
                    subtitle
                }
                Spacer(minLength: Spacing.m)
                VStack(alignment: .trailing, spacing: 6) { buttons; freshness }
            }
            VStack(alignment: .leading, spacing: 8) {
                title.lineLimit(1).minimumScaleFactor(0.6)
                subtitle
                HStack(spacing: 12) { freshness; Spacer(); buttons }
            }
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, 18)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.16, blue: 0.22), Color(red: 0.07, green: 0.10, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                ContourTexture().opacity(0.22)
            }
            .clipShape(RoundedRectangle(cornerRadius: Spacing.radius))
        }
        .padding(.top, Spacing.m)
    }

    private var title: some View {
        Text("Arkansas Tailwaters")
            .font(.system(size: 38, weight: .bold, design: .serif))
            .foregroundStyle(LinearGradient(colors: [.white, RiverPalette.lakeEdge], startPoint: .leading, endPoint: .trailing))
    }

    private var subtitle: some View {
        Text("Generation, flows & trout fishing · Little Red · White · Norfork · Beaver")
            .font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.muted)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button { Task { await store.refreshAll() } } label: {
                Image(systemName: "arrow.clockwise.circle.fill")
            }
            .help("Refresh")
            .disabled(store.state == .loading)
            Button { showAbout = true } label: { Image(systemName: "info.circle.fill") }
                .help("About Arkansas Tailwaters")
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(RiverPalette.lakeEdge)
        .font(.system(size: 24))
    }

    @ViewBuilder private var freshness: some View {
        if store.state == .loading {
            ProgressView().controlSize(.small)
        } else if store.feedGeneratedAt != nil {
            FreshnessLabel(generatedAt: store.feedGeneratedAt, checkedAt: store.lastRefresh)
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

/// Soft topographic lines, drawn once; decoration only.
struct ContourTexture: View {
    var body: some View {
        Canvas { ctx, size in
            for i in 0..<14 {
                var p = Path()
                let y0 = CGFloat(i) * size.height / 10 - size.height * 0.2
                p.move(to: CGPoint(x: 0, y: y0))
                var x: CGFloat = 0
                while x <= size.width {
                    let y = y0 + 10 * sin(x / 90 + CGFloat(i) * 0.7) + 6 * sin(x / 37 + CGFloat(i))
                    p.addLine(to: CGPoint(x: x, y: y))
                    x += 8
                }
                ctx.stroke(p, with: .color(RiverPalette.lakeEdge), lineWidth: 0.8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct HomeFooter: View {
    private let statuses: [GenStatus] = [.off, .low, .soon, .on, .unknown]
    private let sources = "Schedules: SWPA · Flows & lakes: U.S. Army Corps of Engineers, USGS · Weather: NWS · Radar: NOAA MRMS"

    var body: some View {
        // One line when it fits; otherwise the legend stacks above the sources (folded Duo, split view).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) {
                legend
                Spacer()
                Text(sources).foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.m) { legend }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: Spacing.m) { item(statuses[0]); item(statuses[1]) }
                        HStack(spacing: Spacing.m) { item(statuses[2]); item(statuses[3]) }
                        item(statuses[4])
                    }
                }
                Text(sources).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var legend: some View { ForEach(statuses, id: \.label) { item($0) } }

    private func item(_ s: GenStatus) -> some View {
        Label(s.short, systemImage: "circle.fill").foregroundStyle(s.color).fixedSize()
    }
}

/// Home card: the river's own outline (lake + tailwater) as art, live status, and today's run of the dam.
struct RiverCard: View {
    @Environment(FeedStore.self) private var store
    let id: String
    let feed: DamFeed?
    var compact = false
    /// Kept for callers; the layout is now chosen from the card's own width (see `headerArt`).
    var artInHeader = false
    /// The card's width, measured. Same rule as the web and Android apps: the outline never shares space with
    /// text. Narrow cards (< 480 pt) put it small beside the title; wider cards give it its own box at the
    /// right, below the title, and hold the status and flies to the rest of the width, 16 pt or more away.
    @State private var width: CGFloat = 0
    private var headerArt: Bool { artInHeader || width < 480 }
    private var textMax: CGFloat { headerArt ? .infinity : max(160, width * 0.62 - 36) }

    var body: some View {
        let map = RiverMap.load(id)
        let now = store.now
        // Nothing to show after trying is "unknown", never a blank that could be read as "off".
        let status = feed?.genStatus(now: now) ?? (store.attempted.contains(id) ? .unknown : nil)
        let tint = status?.color ?? Theme.water
        ZStack(alignment: .topLeading) {
            // Backdrop: deep water gradient with a glow in the status colour.
            LinearGradient(colors: [Color(red: 0.07, green: 0.15, blue: 0.21), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            RadialGradient(colors: [tint.opacity(0.22), .clear], center: .topLeading, startRadius: 10, endRadius: 360)
            if let map, !headerArt {
                GeometryReader { g in
                    let w = g.size.width * 0.38
                    RiverOutline(map: map, lineWidth: 3)
                        .frame(width: w, height: 140)
                        .position(x: g.size.width - 20 - w / 2, y: 92 + 70)
                        .shadow(color: RiverPalette.lakeEdge.opacity(0.35), radius: 12)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.title(id, map?.river))
                            .font(.system(compact ? .title2 : .title, design: .serif).weight(.bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(map?.name ?? "") Dam").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.muted)
                    }
                    if headerArt, let map {
                        Spacer(minLength: 0)
                        RiverOutline(map: map, lineWidth: 2)
                            .frame(width: 80, height: 56)
                            .shadow(color: RiverPalette.lakeEdge.opacity(0.35), radius: 8)
                            .accessibilityHidden(true)
                    }
                }
                if let status {
                    VStack(alignment: .leading, spacing: 5) {
                        StatusChip(status: status)
                        if let feed { ReadingLines(feed: feed, now: now) }
                        else { UnsureText("\(DamFeed.unknownNote) Release and schedule unavailable.") }
                    }
                    .frame(maxWidth: textMax, alignment: .leading)
                }
                if let feed {
                    let rel = feed.releaseInfo(now: now), lv = feed.levels(now: now)
                    if let (heading, flies) = feed.flyPicks(now: now) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(heading)
                                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
                            Text(flies).font(.system(.callout, design: .rounded)).lineLimit(2)
                        }
                        .frame(maxWidth: textMax, alignment: .leading)
                        .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: compact ? 14 : 22) {
                        BigStat(label: "Release", value: rel.cfs.map(Dates.whole) ?? "–", unit: "cfs", note: rel.sub.isEmpty ? nil : rel.sub)
                        BigStat(label: "Units", value: feed.current.unitsEquiv.map { String(format: "%.1f", $0) } ?? "–",
                                unit: feed.dam.unitsText)
                        BigStat(label: "Lake", value: lv.lake.map { String(format: "%.1f", $0) } ?? "–", unit: "ft",
                                note: lv.lakeNote.isEmpty ? lv.vsFull.map { String(format: "%+.1f vs full", $0) } : lv.lakeNote)
                    }
                    if rel.cfs == nil && rel.anyKnown { Text(rel.parts).font(.caption).foregroundStyle(Theme.muted) }
                    Label("Next: \(feed.nextGeneration(now: now).summary(now: now))", systemImage: "clock")
                        .font(.system(.callout, design: .rounded).weight(.medium))
                    TwoDayStrip(feed: feed)
                } else if status == nil {
                    // Skeleton while the feed loads.
                    Capsule().fill(.white.opacity(0.08)).frame(width: 140, height: 22)
                    Spacer(minLength: 0)
                    HStack(spacing: 22) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.07)).frame(width: 70, height: 38)
                        }
                    }
                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.06)).frame(height: 34)
                }
            }
            .padding(Spacing.l - 4)
        }
        .background(GeometryReader { g in Color.clear.preference(key: CardWidthKey.self, value: g.size.width) })
        .onPreferenceChange(CardWidthKey.self) { width = $0 }
        .clipShape(RoundedRectangle(cornerRadius: Spacing.radius))
        .overlay(RoundedRectangle(cornerRadius: Spacing.radius).stroke(tint.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: Spacing.radius))
        .accessibilityElement(children: .combine)
    }
}

private struct CardWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The generation status in a capsule: the same words, symbol and colour everywhere.
struct StatusChip: View {
    let status: GenStatus
    var body: some View {
        Label(status.label, systemImage: status.symbol)
            .font(.system(.caption, design: .rounded).bold())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(status.color.opacity(0.2), in: Capsule())
            .overlay(Capsule().stroke(status.color.opacity(0.45), lineWidth: 0.8))
            .foregroundStyle(status.color)
    }
}

/// Something the reader must know, or that we don't know.
struct WarnText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
    }
}

/// Old or missing readings get a larger warning than the other notes.
struct UnsureText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RiverPalette.statusSoon.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// The safety warning, on every screen with flow or generation.
struct SafetyCard: View {
    var body: some View {
        Text(DamFeed.safetyNote).font(.footnote.weight(.semibold)).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 10)
            .background(RiverPalette.statusSoon.opacity(0.12))
            .overlay(alignment: .leading) { Rectangle().fill(RiverPalette.statusSoon).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RiverPalette.statusSoon.opacity(0.35), lineWidth: 1))
    }
}

/// The same, as a card across the top of a screen.
struct WarnCard: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .cardStyle()
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RiverPalette.statusSoon.opacity(0.35), lineWidth: 1))
    }
}

/// Under every status: when it was measured, and what it does not tell you.
struct ReadingLines: View {
    let feed: DamFeed
    let now: Date
    var showCaution = true

    var body: some View {
        let seen = feed.observedText(now: now), caution = feed.caution(now: now)
        if !seen.isEmpty { Text(seen).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        if showCaution && !caution.isEmpty {
            if feed.genStatus(now: now).unsure { UnsureText(caution) } else { WarnText(caution) }
        }
    }
}

extension RiverCard {
    /// Card title; the two White River dams are told apart.
    static func title(_ id: String, _ river: String?) -> String {
        switch id {
        case "beaver": return "Upper White River"
        default: return river ?? "River"
        }
    }
}

extension DamFeed {
    /// Up to three fly names suited to the current water. When we can't tell what the water is doing, neither list is used.
    func flyPicks(now: Date) -> (String, String)? {
        if let hot = flyReport?.hotFly {
            let head = (hot.label ?? "Hot fly").uppercased() + (hot.date.map { " · " + shortDate($0) } ?? "")
            return (head, ([hot.title] + (hot.also ?? []).prefix(2)).joined(separator: " · "))
        }
        let low = lowWater(now: now)
        let list = low.flatMap { $0 ? flyReport?.lowWater : flyReport?.generation }
        let names = (list ?? []).prefix(3).map(\.name)
        if let low, !names.isEmpty { return (low ? "FLIES TO TRY · LOW WATER" : "FLIES TO TRY · GENERATION", names.joined(separator: " · ")) }
        // Otherwise, what the latest published reports say is working.
        let items = riverReport?.items ?? []
        var picked: [String] = []
        for i in items { picked += (i.flies ?? []).map(\.name) }
        for i in items { for e in i.entries ?? [] { picked += e.fliesAndLures ?? [] } }
        var seen = Set<String>()
        let top = picked.filter { seen.insert($0.lowercased()).inserted }.prefix(3)
            .map { $0 == $0.lowercased() ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
        if !top.isEmpty { return ("WORKING IN RECENT REPORTS", top.joined(separator: " · ")) }
        let f = (flies ?? []).prefix(3).map(\.name)
        return f.isEmpty ? nil : ("FLIES TO TRY", f.joined(separator: " · "))
    }
}

struct BigStat: View {
    let label: String
    let value: String
    let unit: String
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                Text(unit).font(.caption).foregroundStyle(Theme.muted)
            }
            if let note { Text(note).font(.caption2).foregroundStyle(Theme.muted) }
        }
    }
}

/// Today and tomorrow, hour by hour: SWPA's schedule where posted (solid), otherwise our likely units (faded).
/// Unknown hours are full-height grey blocks, and hours with only odds are grey bars as high as the odds: neither looks "off".
struct TwoDayStrip: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    var barHeight: CGFloat = 22
    var showLabels = false

    var body: some View {
        let cells = feed.dayHours(Dates.add(0, to: store.now), now: store.now) + feed.dayHours(Dates.add(1, to: store.now), now: store.now)
        let now = Dates.hour(store.now)
        let top = max(1, feed.dam.units ?? 0, Double(cells.compactMap(\.units).max() ?? 0))
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<48, id: \.self) { i in
                    let cell = cells[i]
                    let u = cell.units ?? 0
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(fill(cell))
                        .frame(height: height(cell, top: top))
                        .overlay(alignment: .top) {
                            if showLabels && u > 0 { Text("\(u)").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.black.opacity(0.7)).padding(.top, 2) }
                        }
                        .opacity(i < now ? 0.45 : 1)
                        .overlay(alignment: .bottom) {
                            if i == now { Rectangle().fill(.white).frame(width: 2, height: barHeight + 8).offset(y: 2) }
                        }
                    if i == 23 { Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: barHeight + 4) }
                }
            }
            .frame(height: barHeight + 8, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Today: \(NextGen.words(Array(cells.prefix(24)))). Tomorrow: \(NextGen.words(Array(cells.suffix(24)))).")
            if showLabels {
                GeometryReader { g in
                    ForEach([0, 6, 12, 18, 24, 30, 36, 42], id: \.self) { i in
                        Text(i % 24 == 0 ? (i == 0 ? "Today" : "Tomorrow") : Dates.hourLabel(i % 24))
                            .font(.system(size: 10, weight: i % 24 == 0 ? .semibold : .regular, design: .rounded))
                            .foregroundStyle(i % 24 == 0 ? Color.white : Theme.muted)
                            .position(x: g.size.width * CGFloat(i) / 48 + 22, y: 6)
                    }
                }
                .frame(height: 12)
                let chance = cells.contains { $0.chance }
                // One line when it fits, more on a phone, so no word is cut off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { key; Spacer(); barNote; if chance { chanceNote } }
                    VStack(alignment: .leading, spacing: 4) { HStack(spacing: 14) { key }; barNote; if chance { chanceNote } }
                }
                .font(.system(size: 11, design: .rounded))
            } else {
                // "Today" and "Tomorrow" sit over their halves of the strip; the key shows only if it fits.
                HStack(spacing: 0) {
                    Text("Today").frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        Text("Tomorrow").fixedSize()
                        Spacer(minLength: 4)
                        ViewThatFits(in: .horizontal) {
                            Text("solid = SWPA schedule · faded = likely")
                            Text("faded = likely")
                            Color.clear.frame(width: 1, height: 1)
                        }
                        .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .lineLimit(1)
                .font(.system(size: 10, design: .rounded))
            }
            ForEach(feed.stripNotes(now: store.now), id: \.self) { WarnText($0) }
        }
    }

    @ViewBuilder private var key: some View {
        Label("SWPA schedule", systemImage: "square.fill").foregroundStyle(Theme.gen).fixedSize()
        Label("Likely (our forecast)", systemImage: "square.fill").foregroundStyle(Theme.gen.opacity(0.5)).fixedSize()
        Label("Now", systemImage: "line.diagonal").foregroundStyle(.white).fixedSize()
    }
    private var barNote: some View { Text("Orange bars: height = units running").foregroundStyle(Theme.muted).fixedSize() }
    private var chanceNote: some View { Text("Grey bars, no schedule: height = chance").foregroundStyle(Theme.muted).fixedSize() }

    private func fill(_ c: HourCell) -> Color {
        if c.unknown || c.chance { return RiverPalette.unknown.opacity(0.22) }
        return c.on ? Theme.gen.opacity(c.scheduled ? 1 : 0.5) : .white.opacity(0.10)
    }

    private func height(_ c: HourCell, top: Double) -> CGFloat {
        if c.unknown { return barHeight + 6 }
        if c.chance { return 3 + (barHeight + 3) * (c.p ?? 0) }
        return c.on ? 6 + barHeight * min(1, Double(c.units ?? 1) / top) : 3
    }
}

extension View {
    /// The shared card look: deep gradient, hairline edge, 16 pt corners.
    func cardStyle() -> some View {
        self.background(
            LinearGradient(colors: [Color(red: 0.11, green: 0.14, blue: 0.19), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.06), lineWidth: 1))
    }
}

/// Titled card used for every section on the river screens.
struct Panel<Content: View>: View {
    let title: String?
    var subtitle: String? = nil
    var symbol: String? = nil
    @ViewBuilder var content: Content

    init(_ title: String? = nil, subtitle: String? = nil, symbol: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.symbol = symbol; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                let heading = HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(RiverPalette.lakeEdge) }
                    Text(title).font(.system(.title3, design: .serif).weight(.semibold))
                }
                // Title and subtitle side by side when they fit on one line; otherwise the subtitle goes
                // under the title (folded Duo, split view) instead of both wrapping into a narrow column.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        heading
                        Spacer(minLength: 12)
                        if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Theme.muted).lineLimit(1) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        heading
                        if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Theme.muted) }
                    }
                }
            }
            content
        }
        .padding(Spacing.m + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.11, green: 0.14, blue: 0.19), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: Spacing.radius - 6))
        .overlay(RoundedRectangle(cornerRadius: Spacing.radius - 6).stroke(.white.opacity(0.06), lineWidth: 1))
    }
}

/// Header for a river screen: name, dam, live status and the river's outline.
struct RiverHero: View {
    @Environment(FeedStore.self) private var store
    let damId: String
    let feed: DamFeed?
    var openMap: () -> Void = {}

    var body: some View {
        let map = RiverMap.load(damId)
        let status = feed?.genStatus(now: store.now) ?? (store.attempted.contains(damId) ? .unknown : nil)
        let tint = status?.color ?? Theme.water
        let title = RiverCard.title(damId, map?.river)
        let damName = Text("\(map?.name ?? "") Dam").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.muted)
        // Wide: name and status on the left, the outline on the right. Narrow (folded Duo, split view):
        // stack it, and shrink or drop the outline, so no word ever breaks mid-letter.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 30, weight: .bold, design: .serif))
                    HStack(spacing: 10) { damName; pill(status) }
                    if let feed { ReadingLines(feed: feed, now: store.now, showCaution: false) }
                }
                Spacer()
                if let map { outline(map, width: 190, height: 76) }
            }
            .padding(.horizontal, Spacing.l)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: Spacing.s) {
                    // One line if it fits at full or slightly smaller size ("Little Red River" on a folded Duo);
                    // two lines only for names too long for that.
                    ViewThatFits(in: .horizontal) {
                        Text(title).font(.system(size: 26, weight: .bold, design: .serif)).lineLimit(1)
                        Text(title).font(.system(size: 22, weight: .bold, design: .serif)).lineLimit(1)
                        Text(title).font(.system(size: 26, weight: .bold, design: .serif))
                            .lineLimit(2).minimumScaleFactor(0.6)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    if let map { outline(map, width: 96, height: 40) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { damName.fixedSize(); pill(status) }
                    VStack(alignment: .leading, spacing: 6) { damName.lineLimit(2).minimumScaleFactor(0.8); pill(status) }
                }
                if let feed { ReadingLines(feed: feed, now: store.now, showCaution: false) }
            }
            .padding(.horizontal, Spacing.m)
        }
        .padding(.vertical, 12)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.16, blue: 0.22), Color(red: 0.07, green: 0.10, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [tint.opacity(0.18), .clear], center: .leading, startRadius: 10, endRadius: 420)
                ContourTexture().opacity(0.18)
            }
            .clipShape(RoundedRectangle(cornerRadius: Spacing.radius))
        }
    }
}

extension RiverHero {
    @ViewBuilder fileprivate func pill(_ status: GenStatus?) -> some View {
        if let status { StatusChip(status: status).fixedSize() }
    }

    fileprivate func outline(_ map: RiverMap, width: CGFloat, height: CGFloat) -> some View {
        Button(action: openMap) {
            RiverOutline(map: map, lineWidth: width > 120 ? 2.2 : 1.6)
                .frame(width: width, height: height)
                .shadow(color: RiverPalette.lakeEdge.opacity(0.35), radius: 8)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Open the river map")
    }
}
