import SwiftUI
import Charts

// "More trout water": the Ouachita tailwaters and the Spring River. No SWPA schedule exists for these, so
// instead of generation they show live USGS gauges (flow, stage, water temperature, lake levels),
// weather, the map and regulations.

// MARK: - USGS instantaneous values (waterservices.usgs.gov, public, no key)

struct GaugeSeries: Identifiable {
    var id: String { site + param }
    let site: String
    let siteName: String
    let param: String          // 00060 flow, 00065 gage height, 00010 water temperature
    let points: [(Date, Double)]

    var latest: (Date, Double)? { points.last }

    /// A number that a gauge can have measured. "NaN", "1e400" and the like are damage, and would stop the app when it rounds them.
    static func sane(_ x: Double) -> Bool { x.isFinite && abs(x) < 10_000_000 }
}

enum USGSClient {
    private static let answers = NewestAnswer<[GaugeSeries]>()
    private static let asks = DirectAsk()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    private struct Response: Decodable {
        struct Value: Decodable { let timeSeries: [TS] }
        struct TS: Decodable {
            struct Source: Decodable { struct Code: Decodable { let value: String }; let siteName: String; let siteCode: [Code] }
            struct Variable: Decodable { struct Code: Decodable { let value: String }; let variableCode: [Code]; let noDataValue: Double? }
            struct Values: Decodable { struct V: Decodable { let value: String; let dateTime: String }; let value: [V] }
            let sourceInfo: Source
            let variable: Variable
            let values: [Values]
        }
        let value: Value
    }

    /// Last two days of flow, stage and water temperature for the given USGS sites. Cached 10 minutes.
    static func series(sites: [String], period: String = "P2D", params: String = "00060,00065,00010") async throws -> [GaugeSeries] {
        let key = sites.joined(separator: ",") + period + params
        if let s = answers.recent(key, 300) { return s }
        // First choice: our server's copy (gauges/<site>.json, 7 days, from the new USGS API). The old
        // waterservices.usgs.gov service below shuts down in early 2027 and is only the fallback now.
        if let (s, made) = await fromFeed(sites: sites, period: period, params: params) { return answers.keep(key, s, made: made) }
        if let s = await asks.ask(key, { try await direct(key, sites, period, params) }) ?? answers.recent(key, .infinity) { return s }
        throw URLError(.badServerResponse)
    }

    /// USGS itself. Nil when it has nothing newer than what is held.
    private static func direct(_ key: String, _ sites: [String], _ period: String, _ params: String) async throws -> [GaugeSeries]? {
        let asked = Dates.now()
        var c = URLComponents(string: "https://waterservices.usgs.gov/nwis/iv/")!
        c.queryItems = [.init(name: "format", value: "json"), .init(name: "sites", value: sites.joined(separator: ",")),
                        .init(name: "parameterCd", value: params), .init(name: "period", value: period),
                        .init(name: "siteStatus", value: "all")]
        var req = URLRequest(url: c.url!)
        req.setValue("Tailwater/0.1 (github.com/CRCaldwell/little-red-river)", forHTTPHeaderField: "User-Agent")
        // USGS sometimes answers with an HTML error page when busy: try up to three times.
        var r: Response?
        var lastError: Error = URLError(.badServerResponse)
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .seconds(Double(attempt) * 1.5)) }
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
                r = try JSONDecoder().decode(Response.self, from: data)
                break
            } catch { lastError = error }
        }
        guard let r else { throw lastError }
        let wanted = Set(params.split(separator: ",").map(String.init))
        let out: [GaugeSeries] = r.value.timeSeries.compactMap { ts in
            let noData = ts.variable.noDataValue ?? -999999
            let pts: [(Date, Double)] = (ts.values.first?.value ?? []).compactMap { v in
                guard let d = iso.date(from: v.dateTime) ?? ISO8601DateFormatter().date(from: v.dateTime),
                      let x = Double(v.value), x != noData, GaugeSeries.sane(x) else { return nil }
                return (d, x)
            }
            guard !pts.isEmpty, let site = ts.sourceInfo.siteCode.first?.value,
                  let p = ts.variable.variableCode.first?.value, sites.contains(site), wanted.contains(p) else { return nil }
            return GaugeSeries(site: site, siteName: ts.sourceInfo.siteName, param: p, points: pts)
        }
        let held = answers.recent(key, .infinity), all = answers.join(key, out, made: asked, joined)
        return isNews(out, after: held) ? all : nil
    }

    /// Whether an answer has a reading that is newer than what was held. One without any is kept too, but it doesn't count as an answer,
    /// so that the wait before the next question grows.
    static func isNews(_ new: [GaugeSeries], after held: [GaugeSeries]?) -> Bool {
        new.contains { n in
            guard let at = n.latest?.0 else { return false }
            return held?.first { $0.id == n.id }?.latest.map { at > $0.0 } ?? true
        }
    }

    /// USGS can leave out a gauge, or one of its values. What was read earlier stays, with its own times, for each list that is
    /// missing from the `new` answer or is newer than the one in it. Nil when there is nothing at all.
    static func joined(_ held: [GaugeSeries]?, _ new: [GaugeSeries]) -> [GaugeSeries]? {
        func at(_ s: GaugeSeries) -> Date { s.latest?.0 ?? .distantPast }
        let kept = (held ?? []).filter { h in new.first { $0.id == h.id }.map { at($0) < at(h) } ?? true }
        let all = kept + new.filter { n in !kept.contains { $0.id == n.id } }
        return all.isEmpty ? nil : all
    }
}

extension USGSClient {
    /// gauges/<site>.json from our feed (backend/gauges.py): {"generated_at", "series": {param: [[epoch s, value]]}}.
    private struct FeedGauge: Decodable {
        let generated_at: String
        let series: [String: [[Double]]]
    }

    private static var folder: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed", isDirectory: true) }

    /// Every requested site from the feed, trimmed to `period` (P1D, P2D, P7D) and `params`, with the time the oldest of the files
    /// was made, or nil if any site is missing or its file is damaged or over 75 minutes old (then the caller asks USGS directly).
    /// The files are saved by the same rule as the rest of the feed: when an older one arrives, the newer saved one is used.
    static func fromFeed(sites: [String], period: String, params: String) async -> ([GaugeSeries], made: Date)? {
        let days = Double(period.filter(\.isNumber)) ?? 2
        let since = Dates.now().addingTimeInterval(-days * 86_400)
        let wanted = Set(params.split(separator: ",").map(String.init))
        var out: [GaugeSeries] = [], oldest = Date.distantFuture
        for site in sites {
            let path = "gauges/\(site).json"
            var r = URLRequest(url: Config.feedBase.appendingPathComponent(path), timeoutInterval: 15)
            r.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (data, resp) = try? await URLSession.shared.data(for: r),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let kept = FeedWhole.save(path, data, to: folder.appendingPathComponent(path)),
                  let g = try? JSONDecoder().decode(FeedGauge.self, from: kept),
                  let built = Dates.time(g.generated_at), Dates.now().timeIntervalSince(built) < 75 * 60 else { return nil }
            oldest = min(oldest, built)
            for (param, raw) in g.series where wanted.contains(param) {
                let pts = raw.compactMap { p -> (Date, Double)? in
                    guard p.count >= 2, GaugeSeries.sane(p[1]) else { return nil }
                    let d = Date(timeIntervalSince1970: p[0])
                    return d >= since ? (d, p[1]) : nil
                }
                if !pts.isEmpty { out.append(GaugeSeries(site: site, siteName: site, param: param, points: pts)) }
            }
        }
        return (out, made: oldest)
    }
}

// MARK: - Home card

/// Smaller home card for a trout water: outline art, season, and the main gauge's flow.
struct TroutWaterCard: View {
    @Environment(FeedStore.self) private var store
    let id: String
    @State private var gauges: [GaugeSeries]

    init(id: String, gauges: [GaugeSeries] = []) {
        self.id = id
        _gauges = State(initialValue: gauges)
    }

    var body: some View {
        let map = RiverMap.load(id)
        let w = store.troutWaters[id]
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.07, green: 0.15, blue: 0.21), Color(red: 0.09, green: 0.10, blue: 0.14)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            RadialGradient(colors: [Theme.water.opacity(0.18), .clear], center: .topLeading, startRadius: 10, endRadius: 300)
            if let map {
                GeometryReader { g in
                    RiverOutline(map: map, lineWidth: 2.4)
                        // Lower right, clear of the title and subtitle.
                        .frame(width: g.size.width * 0.36, height: g.size.height * 0.56)
                        .position(x: g.size.width * 0.79, y: g.size.height * 0.66)
                        .shadow(color: RiverPalette.lakeEdge.opacity(0.35), radius: 10)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(w?.name ?? map?.river ?? id).font(.system(.title2, design: .serif).weight(.bold))
                Text(w?.subtitle ?? "").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.muted)
                    .lineLimit(1).frame(maxWidth: 300, alignment: .leading)
                if let s = w?.season {
                    Label(s, systemImage: "calendar")
                        .font(.system(.caption, design: .rounded).bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.water.opacity(0.18), in: Capsule())
                        .foregroundStyle(RiverPalette.lakeEdge)
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 22) {
                    if let f = flow {
                        BigStat(label: "Flow", value: Int(f.1).formatted(), unit: "cfs")
                    }
                    if let t = temp {
                        BigStat(label: "Water", value: "\(Int((t.1 * 9 / 5 + 32).rounded()))", unit: "°F")
                    }
                    if flow == nil && temp == nil {
                        Text("Live USGS gauge").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                if flow != nil || temp != nil {
                    GaugeTimes(values: [("Flow", flow?.0), ("Water temp", temp?.0)], now: store.now).frame(maxWidth: 190, alignment: .leading)
                }
            }
            .padding(Spacing.l - 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: Spacing.radius))
        .overlay(RoundedRectangle(cornerRadius: Spacing.radius).stroke(Theme.water.opacity(0.3), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: Spacing.radius))
        .task(id: "\(id)-\(store.refreshCount)") {
            let sites = map?.gauges?.map(\.usgs) ?? []
            // When this fails, the last readings stay, and their time says how old they are.
            if !sites.isEmpty, let g = try? await USGSClient.series(sites: sites), !Task.isCancelled { gauges = g }
        }
    }

    private var flow: (Date, Double)? { gauges.first { $0.param == "00060" }?.latest }
    private var temp: (Date, Double)? { gauges.first { $0.param == "00010" }?.latest }
}

/// When the gauge values above it were measured; marked when they are too old to stand for the water now.
struct GaugeTime: View {
    let seen: GaugeSeen
    var body: some View {
        Text(seen.text).font(.caption).foregroundStyle(seen.late ? RiverPalette.warnInk : Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The same for several values: one line when they were measured at the same time, else one for each.
struct GaugeTimes: View {
    let values: [(name: String, at: Date?)], now: Date
    var body: some View {
        let lines = GaugeSeen.each(values, now: now)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) { ForEach(Array(lines.enumerated()), id: \.offset) { GaugeTime(seen: $0.element) } }
        }
    }
}

// MARK: - Detail screen

enum TroutTab: String, CaseIterable, Identifiable {
    case now = "Now", weather = "Weather", hatches = "Hatches", maps = "Map", regulations = "Regulations"
    var id: String { rawValue }
}

struct TroutWaterView: View {
    @Environment(FeedStore.self) private var store
    let id: String
    @State private var tab: TroutTab = .now

    var body: some View {
        let map = RiverMap.load(id)
        let w = store.troutWaters[id]
        VStack(spacing: 0) {
            // Wide: name and season on the left, the outline on the right. Narrow (phones): a smaller outline and the season
            // below, so no word breaks.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 6) {
                        title(w?.name ?? map?.river ?? id, 30)
                        HStack(spacing: 10) { subtitle(w); season(w) }
                    }
                    Spacer()
                    if let map { outline(map, width: 190, height: 76) }
                }
                .padding(.horizontal, Spacing.l)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: Spacing.s) {
                        title(w?.name ?? map?.river ?? id, 26).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                        Spacer(minLength: 0)
                        if let map { outline(map, width: 96, height: 40) }
                    }
                    subtitle(w)
                    season(w)
                }
                .padding(.horizontal, Spacing.m)
            }
            .padding(.vertical, 12)
            .background {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.06, green: 0.16, blue: 0.22), Color(red: 0.07, green: 0.10, blue: 0.15)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    ContourTexture().opacity(0.18)
                }
                .clipShape(RoundedRectangle(cornerRadius: Spacing.radius))
            }
            .padding(.horizontal).padding(.top, 8)

            // A scrolling row, as on the dam screens: five tabs don't fit a phone without breaking a word.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TroutTab.allCases) { t in
                        Button { tab = t } label: {
                            Text(t.rawValue).font(.system(.subheadline, design: .rounded).weight(tab == t ? .semibold : .medium))
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(tab == t ? AnyShapeStyle(LinearGradient(colors: [RiverPalette.lakeEdge, Theme.water], startPoint: .top, endPoint: .bottom))
                                                     : AnyShapeStyle(Color.white.opacity(0.06)), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(tab == t ? 0 : 0.08), lineWidth: 1))
                                .foregroundStyle(tab == t ? Color.black : Color.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.top, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SafetyCard()
                    switch tab {
                    case .now: TroutNowView(id: id)
                    case .weather: WeatherView(damId: id)
                    case .hatches: HatchCalendar(river: id)
                    case .maps: RiverMapView(river: .constant(id), showPicker: false)
                    case .regulations:
                        if store.fishing[id] != nil || store.fishingAsked { RegulationsSection(regs: store.fishing[id]?.regulations) }
                        else { ProgressView("Loading regulations…").frame(maxWidth: .infinity) }
                    }
                }
                .padding()
            }
        }
        .background(Theme.bg)
        .task { await store.loadFishing() }
        .navigationTitle(w?.name ?? map?.river ?? "")
    }

    private func title(_ name: String, _ size: CGFloat) -> some View {
        Text(name).font(.system(size: size, weight: .bold, design: .serif))
    }

    private func subtitle(_ w: TroutWater?) -> some View {
        Text(w?.subtitle ?? "").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private func season(_ w: TroutWater?) -> some View {
        if let s = w?.season {
            Label(s, systemImage: "calendar")
                .font(.system(.caption, design: .rounded).bold())
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Theme.water.opacity(0.18), in: Capsule())
                .foregroundStyle(RiverPalette.lakeEdge)
        }
    }

    private func outline(_ map: RiverMap, width: CGFloat, height: CGFloat) -> some View {
        Button { tab = .maps } label: {
            RiverOutline(map: map, lineWidth: 2.2).frame(width: width, height: height)
                .shadow(color: RiverPalette.lakeEdge.opacity(0.35), radius: 8)
        }
        .buttonStyle(.plain).focusEffectDisabled().help("Open the river map")
    }
}

/// Now: NWS alerts, live gauges with a 48-hour chart, the dams along the way, and links.
struct TroutNowView: View {
    @Environment(FeedStore.self) private var store
    let id: String
    @State private var gauges: [GaugeSeries]
    @State private var failed = false

    init(id: String, gauges: [GaugeSeries] = []) {
        self.id = id
        _gauges = State(initialValue: gauges)
    }

    var body: some View {
        let map = RiverMap.load(id)
        VStack(alignment: .leading, spacing: Spacing.m) {
            AlertsBanner(damId: id, expanded: false)
            if let regs = store.fishing[id]?.regulations, regs.whole, let s = regs.summary {
                Panel("On the water", symbol: "figure.fishing") {
                    Text(s).font(.callout)
                }
            }
            if id == "spring_river" {
                Panel("Water temperature", symbol: "thermometer.medium") {
                    Text("Spring-fed, about 58°F at Mammoth Spring year-round, warming or cooling with distance downstream. No USGS temperature gauge on this river.")
                        .font(.callout)
                }
            }
            ForEach((map?.gauges ?? []).filter { $0.params?.contains("lake_level_ft") != true }) { g in gaugePanel(g) }
            let lakes = (map?.gauges ?? []).filter { $0.params?.contains("lake_level_ft") == true }
            if !lakes.isEmpty {
                Panel("Lake levels", subtitle: "Change over the last 48 hours", symbol: "water.waves") {
                    StatRow {
                        ForEach(lakes) { g in
                            let s = gauges.first { $0.site == g.usgs && $0.param == "00065" }
                            // Only from (nearly) two days of readings: a short or missing history says nothing.
                            let change = s.flatMap { s in s.points.first.flatMap { a in s.points.last.flatMap { $0.0.timeIntervalSince(a.0) > 44 * 3600 ? $0.1 - a.1 : nil } } }
                            StatCard(label: g.name, value: s?.latest.map { String(format: "%.1f", $0.1) } ?? "–", unit: "ft",
                                     symbol: "ruler", note: change.map { abs($0) < 0.05 ? "Steady over 48 h" : String(format: "%+.1f ft in 48 h", $0) })
                        }
                    }
                    GaugeTimes(values: lakes.map { g in (name: g.name, at: gauges.first { $0.site == g.usgs && $0.param == "00065" }?.latest?.0) }, now: store.now)
                }
            }
            if failed {
                Text("Couldn't reach the USGS gauges. Pull to refresh or try again later.").font(.footnote).foregroundStyle(Theme.muted)
            }
            if let reaches = map?.reaches, reaches.count > 1 || reaches.first?.generationPhone != nil {
                Panel("Dams and generation", subtitle: "Call before you go: water rises fast when they generate",
                      symbol: "bolt.horizontal") {
                    ForEach(reaches) { r in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.system(.callout, design: .rounded).weight(.semibold))
                                if let d = r.dam { Text(d).font(.caption).foregroundStyle(Theme.muted) }
                            }
                            Spacer()
                            if let p = r.generationPhone, let url = URL(string: "tel:\(p.filter(\.isNumber))") {
                                Link(destination: url) { Label(p, systemImage: "phone") }
                                    .font(.system(.callout, design: .rounded).weight(.semibold))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if let links = map?.links, !links.isEmpty {
                Panel("Links", symbol: "link") {
                    ForEach(links, id: \.self) { l in
                        if let u = l.url.flatMap(URL.init(string:)) {
                            Link(destination: u) { Label(l.title, systemImage: "arrow.up.forward.square") }
                        }
                    }
                }
            }
            Text(map?.isTailwater == false
                 ? "Gauges: U.S. Geological Survey, provisional data. Not an official AGFC or USGS product. Heavy rain can still raise the river fast: watch the water, not just your phone."
                 : "Gauges: U.S. Geological Survey, provisional data. Not an official AGFC, USGS or dam-operator product. Always watch the water, not just your phone.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .task(id: "\(id)-\(store.refreshCount)") { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let sites = RiverMap.load(id)?.gauges?.map(\.usgs) ?? []
        guard !sites.isEmpty else { return }
        do {
            let g = try await USGSClient.series(sites: sites)
            if !Task.isCancelled { gauges = g; failed = false }
        } catch { failed = true }
    }

    @ViewBuilder private func gaugePanel(_ g: MapGauge) -> some View {
        let mine = gauges.filter { $0.site == g.usgs }
        let flow = mine.first { $0.param == "00060" }
        let stage = mine.first { $0.param == "00065" }
        let temp = mine.first { $0.param == "00010" }
        let isLake = g.params?.contains("lake_level_ft") == true
        Panel(g.name, subtitle: "USGS \(g.usgs)",
              symbol: isLake ? "water.waves" : "gauge.with.dots.needle.33percent") {
            if mine.isEmpty {
                Text(g.note ?? (gauges.isEmpty && !failed ? "Loading…" : "No recent readings."))
                    .font(.callout).foregroundStyle(Theme.muted)
            } else {
                StatRow {
                    if let f = flow?.latest { StatCard(label: "Flow", value: Int(f.1).formatted(), unit: "cfs", symbol: "water.waves") }
                    if let s = stage?.latest {
                        StatCard(label: isLake ? "Lake level" : "Gauge height", value: String(format: isLake ? "%.1f" : "%.2f", s.1),
                                 unit: "ft", symbol: "ruler")
                    }
                    if let t = temp?.latest {
                        StatCard(label: "Water temp", value: "\(Int((t.1 * 9 / 5 + 32).rounded()))", unit: "°F", symbol: "thermometer.medium")
                    }
                }
                GaugeTimes(values: [("Flow", flow?.latest?.0), (isLake ? "Lake level" : "Gauge height", stage?.latest?.0), ("Water temp", temp?.latest?.0)], now: store.now)
                if let s = flow ?? stage, s.points.count > 4 {
                    Chart {
                        ForEach(Array(s.points.enumerated()), id: \.offset) { _, p in
                            if s.param == "00060" {
                                AreaMark(x: .value("Time", p.0), y: .value("Value", p.1))
                                    .foregroundStyle(LinearGradient(colors: [Theme.water.opacity(0.45), Theme.water.opacity(0.02)],
                                                                    startPoint: .top, endPoint: .bottom))
                            }
                            LineMark(x: .value("Time", p.0), y: .value("Value", p.1))
                                .foregroundStyle(RiverPalette.lakeEdge)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: s.param == "00060"))
                    .chartYAxisLabel(s.param == "00060" ? "cfs" : "ft")
                    .frame(height: 140)
                    Text("Last 48 hours").font(.caption2).foregroundStyle(Theme.muted)
                }
                if let n = g.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
            }
        }
    }
}

/// Stat cards side by side when they fit, otherwise in one column (phones).
private struct StatRow<Cards: View>: View {
    @ViewBuilder let cards: Cards

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) { cards }
            VStack(spacing: Spacing.m) { cards }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Home section

/// "More trout water" row on the home screen.
struct MoreTroutWater: View {
    let columns: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            let heading = Text("More trout water").font(.system(.title3, design: .serif).weight(.bold))
            let note = Text("No generation schedule · live gauges, weather, maps and regulations")
                .font(.system(.caption, design: .rounded)).foregroundStyle(Theme.muted)
            // Side by side when it fits on one line; otherwise the note goes under the heading.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { heading; note }
                VStack(alignment: .leading, spacing: 2) { heading; note.fixedSize(horizontal: false, vertical: true) }
            }
            CardGrid(ids: Rivers.troutWaterIds, columns: columns) { id in
                NavigationLink(value: RiverRoute.troutWater(id)) {
                    TroutWaterCard(id: id)
                        // Never shorter than the content; equal heights within a row.
                        .frame(minHeight: 170, maxHeight: .infinity, alignment: .top)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
