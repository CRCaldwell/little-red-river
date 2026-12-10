import SwiftUI

/// Full-screen, glanceable river display for Apple TV. Swipe left/right on the remote to change rivers.
struct RiverDisplayView: View {
    @Environment(FeedStore.self) private var store
    @AppStorage("tv.damId") private var damId = "greers_ferry"
    @State private var clock = Date()
    private let timer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            TVTheme.bg.ignoresSafeArea()
            if let f = store.feeds[damId] {
                content(f)
            } else if case .failed(let msg) = store.state {
                Text("Can't load river data.\n\(msg)").font(.title2).foregroundStyle(TVTheme.muted).multilineTextAlignment(.center)
            } else {
                ProgressView("Loading river data…")
            }
        }
        .onReceive(timer) { clock = $0 }
        .focusable()
        .onMoveCommand { dir in
            guard let ids = store.index?.dams.map(\.id), ids.count > 1, let i = ids.firstIndex(of: damId) else { return }
            if dir == .right { damId = ids[(i + 1) % ids.count] }
            if dir == .left { damId = ids[(i - 1 + ids.count) % ids.count] }
        }
    }

    private func content(_ f: DamFeed) -> some View {
        let c = f.current
        let today = Dates.todayString()
        let tomorrow = Dates.day.string(from: Dates.calendar.date(byAdding: .day, value: 1, to: Date())!)
        return VStack(alignment: .leading, spacing: 22) {
            // header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(f.dam.name) Dam").font(.system(size: 64, weight: .bold))
                    Text(f.dam.river).font(.title3).foregroundStyle(TVTheme.muted)
                }
                Spacer(minLength: 40)
                // Our own river map (USGS outline, C&R areas in red, access points as dots).
                if let map = RiverMap.load(damId) {
                    RiverMapCanvas(map: map, labels: false, markerSize: 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 124)
                        .background(TVTheme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 20))
                }
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(clock.formatted(date: .omitted, time: .shortened)).font(.system(size: 64, weight: .semibold).monospacedDigit())
                    Text(clock.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.title3).foregroundStyle(TVTheme.muted)
                }
            }

            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 28) {
                    // right now
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Right now").font(.title3).foregroundStyle(TVTheme.muted)
                        let st = f.genStatus
                        Label(st.label, systemImage: st.symbol)
                            .font(.system(size: 76, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(st.color)
                        Grid(alignment: .leading, horizontalSpacing: 48, verticalSpacing: 20) {
                            GridRow {
                                TVStat("Generation", c.genMwh.map { "\(Int($0.rounded()))" }, "MWh")
                                TVStat("Units", c.unitsEquiv.map { String(format: "%.1f", $0) }, "of \(f.dam.units)")
                                TVStat("Release", c.releaseCfs.map { Int($0).formatted() }, "cfs")
                            }
                            GridRow {
                                TVStat("Lake", c.lakeFt.map { String(format: "%.2f", $0) }, "ft")
                                TVStat("vs. full pool", c.lakeVsTopConservationFt.map { String(format: "%+.1f", $0) }, "ft")
                                TVStat("Tailwater", c.tailwaterFt.map { String(format: "%.2f", $0) }, "ft")
                            }
                        }
                    }
                    .padding(36)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TVTheme.card, in: RoundedRectangle(cornerRadius: 28))
                // today, hour by hour
                VStack(alignment: .leading, spacing: 12) {
                    let sched = store.schedule(dam: damId, date: today)
                    let day = f.schedule.first(where: { $0.date == today })
                    let fc = f.forecast.first(where: { $0.date == today })
                    Text(sched != nil ? "Today · \(sched!.reduce(0, +)) MWh scheduled" : "Today · schedule not posted yet")
                        .font(.title3).foregroundStyle(TVTheme.muted)
                    Text(sched != nil ? "Orange = SWPA schedule, white = actually ran" : "Forecast odds by hour")
                        .font(.caption).foregroundStyle(TVTheme.muted)
                    TodayBars(scheduled: sched, actual: day?.actualMwh, odds: fc?.hourlyP,
                              maxMw: Double(f.dam.units) * f.dam.unitMw, nowHour: Dates.currentHour())
                        .frame(height: 150)
                }
                }

                // tomorrow + flies
                VStack(alignment: .leading, spacing: 20) {
                    Text("Tomorrow").font(.title3).foregroundStyle(TVTheme.muted)
                    if let s = store.schedule(dam: damId, date: tomorrow) {
                        let runs = s.indices.filter { s[$0] > 0 }
                        Text(runs.isEmpty ? "No generation scheduled" : "Scheduled: " + runs.map(Dates.hourLabel).joined(separator: ", "))
                            .font(.system(size: 40, weight: .semibold))
                    } else if let t = f.forecast.first(where: { $0.date == tomorrow }) {
                        Text("\(Int((t.pGenerate * 100).rounded()))% chance of generation").font(.system(size: 40, weight: .semibold))
                        HourStrip(values: t.hourlyP.map { TVTheme.risk($0) })
                            .frame(height: 36)
                        if let rain = f.rainForecast.first(where: { $0.date == tomorrow }) {
                            Text(String(format: "Rain %.2f in (%d%%)", rain.rainIn, rain.pop)).font(.title3).foregroundStyle(TVTheme.muted)
                        }
                    }
                    Divider()
                    Text("Recommended flies" + (f.flyReport?.season.map { " · \($0)" } ?? ""))
                        .font(.title3).foregroundStyle(TVTheme.muted)
                    let flies = f.topFlies
                    if flies.isEmpty {
                        Text("Weekly guide and fly shop report coming soon.").font(.title3)
                    } else {
                        // Fly names only (sizes included): notes were cut off mid-word across the room.
                        // The phone app shows the full notes.
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(flies.prefix(4), id: \.self) { fly in
                                HStack(spacing: 14) {
                                    Circle().fill(RiverPalette.statusOff).frame(width: 12, height: 12)
                                    Text(fly.name).font(.system(size: 36, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                }
                            }
                        }
                        if let r = f.riverReport?.newest {
                            Text("Latest report: \(r.reporter ?? r.source ?? "guide report")" + (r.latestDate.map { ", \($0)" } ?? ""))
                                .font(.callout).foregroundStyle(TVTheme.muted).lineLimit(1)
                        }
                        Text(FlyReport.draftLabel).font(.caption).foregroundStyle(TVTheme.muted)
                    }
                }
                .padding(36)
                .frame(width: 720, alignment: .leading)
                .background(TVTheme.card, in: RoundedRectangle(cornerRadius: 28))
            }

            HStack {
                Text("Updated \(Dates.iso.date(from: f.generatedAt)?.formatted(date: .omitted, time: .shortened) ?? "–")")
                Spacer()
                Text("SWPA · U.S. Army Corps of Engineers · NWS. Not an official product. Water rises fast below the dam.")
            }
            .font(.caption).foregroundStyle(TVTheme.muted)
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 32)
    }
}

private struct TVStat: View {
    let label: String, value: String?, unit: String
    init(_ label: String, _ value: String?, _ unit: String) { self.label = label; self.value = value; self.unit = unit }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundStyle(TVTheme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value ?? "–").font(.system(size: 52, weight: .bold).monospacedDigit())
                Text(unit).font(.callout).foregroundStyle(TVTheme.muted)
            }
        }
    }
}

private struct HourStrip: View {
    let values: [Color]
    var body: some View {
        HStack(spacing: 2) { ForEach(values.indices, id: \.self) { Rectangle().fill(values[$0]) } }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct TodayBars: View {
    let scheduled: [Int]?
    let actual: [Double?]?
    let odds: [Double]?
    let maxMw: Double
    let nowHour: Int

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<24, id: \.self) { h in
                        let s = scheduled?[h]
                        let frac: Double = s.map { max(0.03, Double($0) / maxMw) } ?? (odds?[h] ?? 0.03)
                        let color: Color = s.map { $0 > 0 ? TVTheme.gen : Color.white.opacity(0.12) } ?? TVTheme.risk(odds?[h] ?? 0)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(color)
                                .frame(height: geo.size.height * min(1, frac))
                            if let a = actual?[h] ?? nil, a >= 1 {
                                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.9))
                                    .frame(width: 10, height: geo.size.height * min(1, a / maxMw))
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
                    Text(Dates.hourLabel(h)).font(.caption2).foregroundStyle(TVTheme.muted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

