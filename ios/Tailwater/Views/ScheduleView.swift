import SwiftUI
import Charts

/// CFS-style weekday schedule, plus what actually ran (from the Corps' meter).
struct ScheduleView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String
    @State private var selected: String = Dates.todayString()

    /// The last seven dates (oldest first), Monday-first buttons like SWPA's pages.
    private var week: [String] {
        let cal = Dates.calendar
        return (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }.map { Dates.day.string(from: $0) }
    }

    var body: some View {
        let day = feed.schedule.first(where: { $0.date == selected })
        let mw = store.schedule(dam: damId, date: selected)
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: 8) {
                ForEach(week, id: \.self) { d in
                    let on = d == selected
                    let total = store.schedule(dam: damId, date: d)?.reduce(0, +)
                    Button { selected = d } label: {
                        VStack(spacing: 2) {
                            Text(weekday(d)).font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(on ? Color.black.opacity(0.7) : Theme.muted)
                            Text(dayNum(d)).font(.system(.title2, design: .rounded).weight(.bold))
                            Text(total.map { $0 > 0 ? "\($0) MWh" : "off" } ?? "–")
                                .font(.system(size: 10, design: .rounded))
                                .foregroundStyle(on ? Color.black.opacity(0.7) : ((total ?? 0) > 0 ? Theme.gen : Theme.muted))
                        }
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(on ? AnyShapeStyle(LinearGradient(colors: [RiverPalette.lakeEdge, Theme.water], startPoint: .top, endPoint: .bottom))
                                       : AnyShapeStyle(Color.white.opacity(0.05)), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(on ? 0 : 0.07), lineWidth: 1))
                        .foregroundStyle(on ? .black : .white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(longDate(d))
                }
            }

            if let mw {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Spacing.m) {
                        VStack(spacing: Spacing.m) { chartPanel(mw: mw, day: day); ScheduleReliability(feed: feed) }
                            .frame(minWidth: 520)
                        tablePanel(mw: mw, day: day).frame(width: 380)
                    }
                    VStack(spacing: Spacing.m) { chartPanel(mw: mw, day: day); tablePanel(mw: mw, day: day); ScheduleReliability(feed: feed) }
                }
            } else {
                Panel(longDate(selected), symbol: "calendar") {
                    Text("No SWPA schedule saved for this day yet. SWPA posts each day's schedule the same morning and overwrites it a week later; this app keeps a copy.")
                        .foregroundStyle(Theme.muted)
                }
                ScheduleReliability(feed: feed)
            }
        }
    }

    private func chartPanel(mw: [Int], day: ScheduleDay?) -> some View {
        Panel(longDate(selected), subtitle: "Scheduled vs. metered, MW per hour", symbol: "calendar") {
            ScheduleChart(bars: bars(mw: mw, day: day), nowHour: selected == Dates.todayString() ? Dates.currentHour() : nil)
            .frame(height: 240)
            totals(mw: mw, day: day)
            if let day, day.versions > 1 {
                Text("SWPA revised this schedule \(day.versions - 1) time(s); showing the latest.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    struct Bar: Identifiable {
        let id: String
        let x0: Double
        let x1: Double
        let v: Double
        let series: String
    }

    private func bars(mw: [Int], day: ScheduleDay?) -> [Bar] {
        var out: [Bar] = []
        for h in 0..<24 {
            let x = Double(h)
            out.append(Bar(id: "s\(h)", x0: x - 0.42, x1: x + 0.42, v: Double(mw[h]), series: "SWPA schedule"))
            if let a = day?.actualMwh[h] {
                out.append(Bar(id: "a\(h)", x0: x - 0.16, x1: x + 0.16, v: a, series: "Actual (Corps)"))
            }
        }
        return out
    }

    private func tablePanel(mw: [Int], day: ScheduleDay?) -> some View {
        Panel("Hour by hour", symbol: "list.bullet") {
            header
            ForEach(0..<24, id: \.self) { h in
                row(h: h, mw: mw[h], actual: day?.actualMwh[h] ?? nil)
            }
        }
    }

    private func weekday(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "" }
        return d == Dates.todayString() ? "TODAY" : date.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }

    private func dayNum(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "" }
        return date.formatted(.dateTime.day())
    }

    private var header: some View {
        HStack {
            Text("Time").frame(width: 56, alignment: .leading)
            Spacer()
            Text("Sched MW").frame(width: 80, alignment: .trailing)
            Text("Units").frame(width: 50, alignment: .trailing)
            Text("Actual").frame(width: 64, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
        .padding(.horizontal, 6)
    }

    private func row(h: Int, mw: Int, actual: Double?) -> some View {
        let isNow = selected == Dates.todayString() && h == Dates.currentHour()
        return HStack {
            Text(Dates.hourLabel(h)).frame(width: 56, alignment: .leading)
            Spacer()
            Text("\(mw)").frame(width: 80, alignment: .trailing)
                .foregroundStyle(mw > 0 ? Theme.gen : .primary)
            Text(String(format: "%.1f", Double(mw) / feed.dam.unitMw)).frame(width: 50, alignment: .trailing)
            Text(actual.map { "\(Int($0.rounded()))" } ?? "·").frame(width: 64, alignment: .trailing)
                .foregroundStyle((actual ?? 0) >= 10 ? Theme.gen : Theme.muted)
        }
        .font(.system(.callout, design: .rounded).monospacedDigit())
        .padding(.vertical, 3).padding(.horizontal, 6)
        .background(isNow ? Theme.water.opacity(0.18) : (h % 2 == 0 ? Color.white.opacity(0.025) : .clear), in: RoundedRectangle(cornerRadius: 6))
    }

    private func totals(mw: [Int], day: ScheduleDay?) -> some View {
        let act = day?.actualMwh.compactMap { $0 }.reduce(0, +)
        return HStack {
            Text("Total").bold()
            Spacer()
            Text("\(mw.reduce(0, +)) MWh scheduled").monospacedDigit()
            if let act { Text("· \(Int(act.rounded())) actual").monospacedDigit().foregroundStyle(Theme.muted) }
        }
        .font(.subheadline)
    }

    private func letter(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "?" }
        let wd = Dates.calendar.component(.weekday, from: date)
        return ["S", "M", "T", "W", "T", "F", "S"][wd - 1]
    }

    private func longDate(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return d }
        return date.formatted(.dateTime.weekday(.wide).month().day())
    }
}

/// How well SWPA's schedule matched reality over the saved days.
struct ScheduleReliability: View {
    let feed: DamFeed
    var body: some View {
        let past = feed.schedule.filter { $0.date < Dates.todayString() && $0.actualMwh.contains { $0 != nil } }
        let sched = past.map(\.scheduledMwh).reduce(0, +)
        let act = past.flatMap { $0.actualMwh.compactMap { $0 } }.reduce(0, +)
        let daysMatch = past.filter { ($0.scheduledMwh > 0) == ($0.actualMwh.compactMap { $0 }.reduce(0, +) >= 20) }.count
        return Panel("Schedule vs. actual", subtitle: "last \(past.count) days", symbol: "checkmark.seal") {
            if past.isEmpty {
                Text("Builds up as the app archives schedules.").foregroundStyle(Theme.muted)
            } else {
                Text("Scheduled \(sched) MWh, actually generated \(Int(act.rounded())) MWh. The schedule called generation correctly on \(daysMatch) of \(past.count) days.")
                Text("Generation often starts an hour or two later and runs lighter than SWPA's plan.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// Scheduled MW (wide) with the Corps' metered value (narrow) over it, hour by hour.
struct ScheduleChart: View {
    let bars: [ScheduleView.Bar]
    let nowHour: Int?

    var body: some View {
        Chart {
            ForEach(bars) { b in mark(b) }
            if let h = nowHour {
                RuleMark(x: .value("Now", Double(h))).foregroundStyle(Color.white.opacity(0.6))
            }
        }
        .chartForegroundStyleScale(["SWPA schedule": Theme.gen, "Actual (Corps)": RiverPalette.lakeEdge])
        .chartXScale(domain: -0.5...23.5)
        .chartXAxis { xAxis }
        .chartYAxis { AxisMarks(position: .leading) }
    }

    private func mark(_ b: ScheduleView.Bar) -> some ChartContent {
        let x0: PlottableValue<Double> = .value("Hour", b.x0)
        let x1: PlottableValue<Double> = .value("Hour", b.x1)
        let y0: PlottableValue<Double> = .value("MW", 0.0)
        let y1: PlottableValue<Double> = .value("MW", b.v)
        let series: PlottableValue<String> = .value("Series", b.series)
        return RectangleMark(xStart: x0, xEnd: x1, yStart: y0, yEnd: y1).foregroundStyle(by: series)
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: [0.0, 3.0, 6.0, 9.0, 12.0, 15.0, 18.0, 21.0]) { v in
            AxisGridLine()
            AxisValueLabel {
                if let h = v.as(Double.self) { Text(Dates.hourLabel(Int(h))) }
            }
        }
    }
}
