import Combine
import SwiftUI
#if canImport(Tailwater)
@testable import Tailwater   // only in the Mac test bundle, which draws this screen to check it
#endif

/// Full-screen, glanceable river display for Apple TV. Swipe left/right on the remote to change rivers, press Select for the river map.
struct RiverDisplayView: View {
    @Environment(FeedStore.self) private var store
    @AppStorage("tv.damId") private var damId = "greers_ferry"
    @State private var clock = Date()
    /// The river map fills the screen; 0 = the whole river, then its stretches.
    @State var mapUp = false
    @State private var stretch = 0
    private let timer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            TVTheme.bg.ignoresSafeArea()
            if mapUp, let ground = TVMap.ground(damId) {
                TVMap(ground: ground, stretch: stretch, day: RiverChart.riverDay(store.now))
            } else if let f = store.feeds[damId] {
                content(f)
            } else if store.attempted.contains(damId) {
                unavailable
            } else {
                VStack(spacing: 36) { safety; ProgressView("Loading river data…") }.padding(80)
            }
        }
        .onReceive(timer) { clock = $0 }
        .focusable()
        .onMoveCommand { dir in
            if mapUp, dir == .up || dir == .down {
                let all = (TVMap.ground(damId)?.scene.sections.count ?? 0) + 1
                stretch = (stretch + (dir == .down ? 1 : all - 1)) % all
                return
            }
            guard let ids = store.index?.dams.map(\.id), ids.count > 1, let i = ids.firstIndex(of: damId) else { return }
            if dir == .right { damId = ids[(i + 1) % ids.count]; stretch = 0 }
            if dir == .left { damId = ids[(i - 1 + ids.count) % ids.count]; stretch = 0 }
        }
        .onTapGesture { mapUp.toggle(); stretch = 0 }
        .onExitCommand(perform: mapUp ? { mapUp = false } : nil)
        // The rules change at midnight on the river, not a minute later.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RiverChart.untilMidnight(Dates.now()) + 0.05))
                store.tick()
            }
        }
        // The conditions are what this screen is for: a map nobody is looking at gives way to them.
        .task(id: "\(mapUp) \(damId) \(stretch)") {
            guard mapUp, (try? await Task.sleep(for: .seconds(120))) != nil else { return }
            mapUp = false
        }
    }

    /// A river whose file could not be read: named, with nothing known about it and nothing left over from another river.
    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 36) {
            header
            safety
            Label(GenStatus.unknown.label, systemImage: GenStatus.unknown.symbol)
                .font(.system(size: 76, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(GenStatus.unknown.color)
            Text(DamFeed.unknownNote).font(.tvText).foregroundStyle(RiverPalette.warnInk)
            Text("Total release, schedule and forecast unavailable.").font(.tvText).foregroundStyle(TVTheme.muted)
            if case .failed(let msg) = store.state { Text(msg).font(.tvText).foregroundStyle(TVTheme.muted) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 44)
        .ignoresSafeArea()   // these are the margins; the Apple TV's own would be added to them
    }

    /// The safety warning, in every state.
    private var safety: some View {
        Text(DamFeed.safetyNote).font(.system(size: 28, weight: .semibold)).foregroundStyle(RiverPalette.warnInk)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 10)
            .background(RiverPalette.statusSoon.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(FeedCheck.identity[damId]?["name"] ?? store.feeds[damId]?.dam.name ?? damId) Dam").font(.system(size: 52, weight: .bold))
                Text(FeedCheck.identity[damId]?["river"] ?? store.feeds[damId]?.dam.river ?? "").font(.tvText).foregroundStyle(TVTheme.muted)
            }
            .lineLimit(1).fixedSize()
            Spacer(minLength: 40)
            if let ground = TVMap.ground(damId) {
                HStack(spacing: 20) {
                    RiverMapPicture(ground: ground, names: false, ink: .slate, day: RiverChart.riverDay(store.now))
                        .frame(width: 180, height: 100)   // no wider than the ground drawn around the White River, or its edges show
                        .clipShape(RoundedRectangle(cornerRadius: 20))   // the lake is larger than the box
                    Text("Select: river map").font(.tvSmall.weight(.semibold)).lineLimit(1).fixedSize()
                }
            }
            Spacer(minLength: 40)
            VStack(alignment: .trailing, spacing: 4) {
                Text(clock.formatted(date: .omitted, time: .shortened)).font(.system(size: 52, weight: .semibold).monospacedDigit())
                Text(clock.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.tvText).foregroundStyle(TVTheme.muted)
            }
            .lineLimit(1).fixedSize()
        }
    }

    private func content(_ f: DamFeed) -> some View {
        let c = f.current
        let now = store.now, rel = f.releaseInfo(now: now), lv = f.levels(now: now)
        let today = Dates.add(0, to: now), tomorrow = Dates.add(1, to: now)
        return VStack(alignment: .leading, spacing: 18) {
            header
            safety

            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 18) {
                    // right now
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Right now").font(.tvText).foregroundStyle(TVTheme.muted)
                        let st = f.genStatus(now: now), seen = f.observedText(now: now), caution = f.caution(now: now)
                        Label(st.label, systemImage: st.symbol)
                            .font(.system(size: 64, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(st.color)
                        if !seen.isEmpty { Text(seen).font(.tvText).foregroundStyle(TVTheme.muted) }
                        if !caution.isEmpty { Text(caution).font(st.unsure ? .tvText.bold() : .tvText).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true) }
                        Grid(alignment: .leading, horizontalSpacing: 110, verticalSpacing: 20) {
                            GridRow {
                                TVStat("Generation", c.genMwh.map { "\(Int($0.rounded()))" }, "MWh")
                                TVStat("Units", c.unitsEquiv.map { String(format: "%.1f", $0) }, f.dam.unitsText)
                                TVStat("Release", rel.cfs.map(Dates.whole), rel.cfs == nil ? "unavailable" : rel.sub.isEmpty ? "cfs" : "cfs, \(rel.sub)")
                            }
                            GridRow {
                                TVStat("Lake", lv.lake.map { String(format: "%.2f", $0) }, lv.lake == nil ? "unavailable" : "ft")
                                TVStat("vs. full pool", lv.vsFull.map { String(format: "%+.1f", $0) }, lv.vsFull == nil ? "unavailable" : "ft")
                                TVStat("Tailwater", lv.tailwater.map { String(format: "%.2f", $0) }, lv.tailwater == nil ? "unavailable" : "ft")
                            }
                        }
                        let notes = [rel.cfs == nil && rel.anyKnown ? rel.parts : nil, lv.lakeNote.isEmpty ? nil : "Lake level: \(lv.lakeNote.prefix(1).lowercased() + lv.lakeNote.dropFirst())"].compactMap { $0 }
                        if !notes.isEmpty { Text(notes.joined(separator: " · ")).font(.tvNote).foregroundStyle(TVTheme.muted).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TVTheme.card, in: RoundedRectangle(cornerRadius: 28))
                // today, hour by hour
                VStack(alignment: .leading, spacing: 6) {
                    let hours = f.dayHours(today, now: now)
                    let sched = f.scheduledMw(today)
                    Text(todayTitle(sched, hours, f.forecastAge(now: now).from)).font(.tvText).foregroundStyle(TVTheme.muted)
                    oldSchedule(f, today)
                    Text(sched != nil ? "Orange = SWPA schedule, white = metered, tall grey = unknown" : "Forecast odds by hour, tall grey = unknown")
                        .font(.tvSmall).foregroundStyle(TVTheme.muted)
                    TodayBars(hours: hours, posted: sched != nil, actual: f.schedule.first(where: { $0.date == today })?.actualMwh,
                              maxMw: max(1, f.dam.fullLoad ?? 0, hours.compactMap(\.mw).max() ?? 0), nowHour: Dates.hour(now))
                        .frame(minHeight: 70, maxHeight: 150)   // gives way when there is more to say
                }
                }

                // tomorrow + flies
                VStack(alignment: .leading, spacing: 14) {
                    Text("Tomorrow").font(.tvText).foregroundStyle(TVTheme.muted)
                    let fc = f.outlook(now: now).first(where: { $0.date == tomorrow })
                    Text(tomorrowLine(f.scheduledMw(tomorrow), unitMw: f.dam.unitMw, old: f.scheduleCheck(tomorrow, now: now)?.old == true, f.dayOdds(tomorrow, now: now)))
                        .font(.system(size: 36, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    oldSchedule(f, tomorrow)
                    if f.scheduledMw(tomorrow) == nil, let fc {
                        HourStrip(values: fc.hourlyP.map { RiverPalette.risk($0) })
                            .frame(height: 36)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(fc.inWords)
                        if !f.forecastAge(now: now).late {
                            Text(f.rain(tomorrow, now: now).map { String(format: "Rain %.2f in (%d%%)", $0.rainIn, $0.pop) } ?? "Rain forecast unavailable")
                                .font(.tvText).foregroundStyle(TVTheme.muted)
                        }
                    }
                    Divider()
                    Text("Recommended flies" + (f.flyReport?.season.map { " · \($0)" } ?? ""))
                        .font(.tvText).foregroundStyle(TVTheme.muted)
                    let flies = f.topFlies
                    if flies.isEmpty {
                        Text("No fly list for this river right now.").font(.tvText)
                    } else {
                        // Fly names only (sizes included): notes were cut off mid-word across the room.
                        // The phone app shows the full notes.
                        VStack(alignment: .leading, spacing: 10) {
                            // Fewer when tomorrow needs more words: those must never be cut off.
                            ForEach(flies.prefix(f.scheduleCheck(tomorrow, now: now)?.old == false ? 4 : 2), id: \.self) { fly in
                                HStack(spacing: 14) {
                                    Circle().fill(TVTheme.water).frame(width: 12, height: 12)
                                    Text(fly.name).font(.system(size: 36, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                }
                            }
                        }
                        if let r = f.riverReport?.newest {
                            Text("Latest report: \(r.reporter ?? r.source ?? "guide report")" + (r.latestDate.map { ", \($0)" } ?? ""))
                                .font(.tvNote).foregroundStyle(TVTheme.muted).lineLimit(1)
                        }
                        Text(FlyReport.draftLabel).font(.tvSmall).foregroundStyle(TVTheme.muted)
                    }
                }
                .padding(24)
                .frame(width: 720, alignment: .leading)
                .background(TVTheme.card, in: RoundedRectangle(cornerRadius: 28))
            }

            HStack {
                FreshnessLabel(generatedAt: f.generatedAt.flatMap(Dates.time))
                Spacer()
                Text("SWPA · U.S. Army Corps of Engineers · NWS. Not an official product. Water rises fast below the dam.")
            }
            .font(.tvSmall).foregroundStyle(TVTheme.muted)
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 44)
        .ignoresSafeArea()   // these are the margins; the Apple TV's own would be added to them
    }
}

/// The river map, filling the screen, drawn at twice its size to be read across the room.
struct TVMap: View {
    let ground: RiverGround
    let stretch: Int
    let day: String

    /// The last river's drawing, kept: preparing one takes a moment, and this screen redraws every few seconds.
    @MainActor private static var kept: (id: String, ground: RiverGround)?
    @MainActor static func ground(_ id: String) -> RiverGround? {
        guard let scene = RiverMap.chart(id) else { return nil }
        if let k = kept, k.id == id, k.ground.scene === scene { return k.ground }
        let g = RiverGround(scene)
        kept = (id, g)
        return g
    }

    var body: some View {
        let scene = ground.scene, part = scene.sections.indices.contains(stretch - 1) ? scene.sections[stretch - 1] : nil
        // Words beside the map, not on it: closed water near the dam must never lie under them.
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(scene.riverName).font(.system(size: 44, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Text(part?.name ?? "Whole river").font(.tvText).foregroundStyle(TVTheme.muted)
                ForEach(RiverChart.closedNow(scene, day), id: \.i) { a in
                    Text("Closed today: \(reach(a, scene.damLabel)). No fishing or wading.")
                        .font(.tvNote.weight(.semibold)).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(DamFeed.safetyNote).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
                Text((scene.sections.isEmpty ? "" : "Up or down: next stretch\n") + "Left or right: next river\nBack: conditions").foregroundStyle(TVTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .font(.tvSmall)
            .padding(.leading, 80).padding(.trailing, 28).padding(.vertical, 60)
            .frame(width: 500, alignment: .leading)
            RiverMapPicture(ground: ground, stretch: part, scale: 2, ink: .slate, day: day)
        }
        .ignoresSafeArea()
    }

    private func reach(_ a: RiverChart.Area, _ dam: String) -> String {
        if a.toMile <= 0 { return "below \(dam)" }
        func mile(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(0...1))) }
        return a.toMile < 0.1 ? "the first 100 yards below \(dam)" : "about mile \(mile(a.fromMile))–\(mile(a.toMile)) below \(dam)"
    }
}

extension RiverDisplayView {
    /// The warning for a day whose schedule could not be rechecked with SWPA.
    @ViewBuilder fileprivate func oldSchedule(_ f: DamFeed, _ date: String) -> some View {
        if let check = f.scheduleCheck(date, now: store.now), check.old {
            Text(check.text).font(.tvNote).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Today: 384 MWh scheduled", or exactly what is missing.
private func todayTitle(_ mw: [Double?]?, _ hours: [HourCell], _ from: String?) -> String {
    if let mw {
        let total = Dates.whole(mw.compactMap { $0 }.reduce(0, +))
        return mw.contains { $0 == nil } ? "Today: at least \(total) MWh scheduled (some hours missing)" + (hours.contains { $0.p != nil } ? from.map { " (delayed forecast from \($0))" } ?? "" : "") : "Today: \(total) MWh scheduled"
    }
    return hours.contains { $0.p != nil } ? "Today: schedule unavailable (bars show forecast odds)" + (from.map { " (delayed forecast from \($0))" } ?? "") : "Today: schedule and forecast unavailable"
}

func tomorrowLine(_ mw: [Double?]?, unitMw: Double?, old: Bool, _ odds: Odds?) -> String {
    let forecast = odds?.text ?? "forecast unavailable"
    guard let mw else { return odds == nil ? "Schedule and forecast unavailable" : "Schedule unavailable; \(forecast)" }
    let holes = mw.contains { $0 == nil }, low = mw.contains { ($0 ?? 0) > 0 }
    // Bull Shoals' minimum flow is not a run: it would make every day "12am–12am". Same rule as dayHours.
    let runs = mw.indices.filter { (mw[$0] ?? 0) > 0 && (mw[$0] ?? 0) >= (unitMw ?? 0) * FeedCheck.halfUnit }
    if !runs.isEmpty { return "Scheduled: \(NextGen.stretches(runs))\(holes ? " (some hours missing)" : "")" }
    return holes ? "Schedule incomplete; \(forecast)" : old ? "Schedule not verified; \(forecast)" : low ? "Low output scheduled" : "No generation scheduled"
}

private struct TVStat: View {
    let label: String, value: String?, unit: String
    init(_ label: String, _ value: String?, _ unit: String) { self.label = label; self.value = value; self.unit = unit }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.tvNote).foregroundStyle(TVTheme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value ?? "–").font(.system(size: 44, weight: .bold).monospacedDigit())
                Text(unit).font(.tvNote).foregroundStyle(TVTheme.muted)
            }
        }
        // Read as one figure ("Release 20 cfs"); newer tvOS otherwise reads the figures of a row mixed together.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, value, unit].compactMap { $0 }.joined(separator: " "))
    }
}

private struct HourStrip: View {
    let values: [Color]
    var body: some View {
        HStack(spacing: 2) { ForEach(values.indices, id: \.self) { Rectangle().fill(values[$0]) } }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct TodayBars: View {
    let hours: [HourCell]
    /// True when SWPA has posted any hour of today; otherwise the bars are forecast odds.
    let posted: Bool
    let actual: [Double?]?
    let maxMw: Double
    let nowHour: Int

    /// Height (0 to 1) and colour of one hour. Unknown is a tall grey block, so it can't be read as "off".
    private func bar(_ c: HourCell) -> (Double, Color) {
        if let mw = c.mw { return (max(0.03, mw / maxMw), mw > 0 ? TVTheme.gen : .white.opacity(0.12)) }
        if !posted, let p = c.p { return (max(0.03, p), RiverPalette.risk(p)) }
        return (1, RiverPalette.unknown.opacity(0.22))
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<24, id: \.self) { h in
                        let (frac, color) = bar(hours[h])
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(color)
                                .frame(height: geo.size.height * min(1, frac))
                            // Metered: a white bar, a white tick for a measured zero, and tall grey for an hour that has
                            // ended without a reading.
                            if let a = actual?[h] ?? nil {
                                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.9))
                                    .frame(width: 10, height: max(6, geo.size.height * min(1, a / maxMw)))
                            } else if actual != nil, h < nowHour {
                                RoundedRectangle(cornerRadius: 3).fill(RiverPalette.missing)
                                    .frame(width: 10, height: geo.size.height)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .overlay(alignment: .bottom) {
                            if h == nowHour { RoundedRectangle(cornerRadius: 4).stroke(TVTheme.water, lineWidth: 4) }
                        }
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    Text(Dates.hourLabel(h)).font(.tvSmall).foregroundStyle(TVTheme.muted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}


/// Fixed sizes: the named ones are far larger on the Apple TV than on the Mac that draws this screen to check it.
private extension Font {
    static let tvText = Font.system(size: 28), tvNote = Font.system(size: 24), tvSmall = Font.system(size: 22)
}

enum TVTheme {
    static let bg = Color(red: 0.04, green: 0.07, blue: 0.09)
    static let card = Color(red: 0.08, green: 0.11, blue: 0.15)
    static let water = Color(red: 0.30, green: 0.62, blue: 0.86)
    static let gen = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let calm = Color(red: 0.35, green: 0.75, blue: 0.50)
    static let muted = Color.white.opacity(0.55)
}
