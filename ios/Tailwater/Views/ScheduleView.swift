import SwiftUI
import Charts

/// CFS-style weekday schedule, plus what actually ran (from the Corps' meter).
struct ScheduleView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String
    @State private var selected: String = Dates.todayString()
    /// 0 = the Sunday-to-Saturday week that holds today; -1 last week, +1 next week.
    @State private var weekOffset = 0
    /// Our feed keeps about two weeks of saved schedules, and SWPA never posts more than a few days ahead.
    private let weekRange = -2...1
    private var today: String { Dates.add(0, to: store.now) }

    /// The seven dates (Sunday first) of the week `weekOffset` away from this one.
    private func week(_ offset: Int) -> [String] {
        let cal = Dates.calendar
        let today = cal.startOfDay(for: store.now)
        let sunday = cal.date(byAdding: .day, value: 1 - cal.component(.weekday, from: today) + 7 * offset, to: today) ?? today
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: sunday) }.map { Dates.day.string(from: $0) }
    }

    private func goToWeek(_ offset: Int) {
        guard weekRange.contains(offset), offset != weekOffset else { return }
        let days = week(offset)
        withAnimation(.easeInOut(duration: 0.2)) {
            weekOffset = offset
            if days.contains(today) { selected = today }
            else if offset > 0 { selected = days[0] }     // next week: start with its Sunday
            else { selected = days[6] }                   // past weeks: start with their Saturday
        }
    }

    private var weekTitle: String {
        switch weekOffset {
        case 0: return "This week"
        case 1: return "Next week"
        case -1: return "Last week"
        default: return "\(-weekOffset) weeks ago"
        }
    }

    private var weekRangeLabel: String {
        let days = week(weekOffset)
        guard let a = Dates.day.date(from: days[0]), let b = Dates.day.date(from: days[6]) else { return "" }
        return "\(a.formatted(Dates.style.month(.abbreviated).day())) – \(b.formatted(Dates.style.month(.abbreviated).day()))"
    }

    /// True if SWPA has posted any day of next week (shown as a dot on the Next arrow).
    private var nextWeekPosted: Bool {
        week(weekOffset + 1).contains { $0 > today && feed.scheduledMw($0) != nil }
    }

    var body: some View {
        let day = feed.schedule.first(where: { $0.date == selected })
        let mw = feed.scheduledMw(selected)
        VStack(alignment: .leading, spacing: Spacing.m) {
            weekHeader
            HStack(spacing: 8) {
                ForEach(week(weekOffset), id: \.self) { d in
                    let on = d == selected
                    let mw = feed.scheduledMw(d), total = mw.map { $0.compactMap { $0 }.reduce(0, +) }, holes = mw?.contains { $0 == nil } ?? false
                    let old = d >= today && feed.scheduleCheck(d, now: store.now)?.old == true
                    Button { selected = d } label: {
                        VStack(spacing: 2) {
                            Text(weekday(d)).font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(on ? Color.black.opacity(0.7) : Theme.muted)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            Text(dayNum(d)).font(.system(.title2, design: .rounded).weight(.bold))
                                .lineLimit(1).minimumScaleFactor(0.6)
                            // Narrow strip (folded Duo, split view): drop the unit rather than break the number.
                            ViewThatFits(in: .horizontal) {
                                Text(dayTotal(total, holes: holes, old: old, unit: " MWh"))
                                Text(dayTotal(total, holes: holes, old: old, unit: "")).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(on ? Color.black.opacity(0.7) : ((total ?? 0) > 0 ? Theme.gen : Theme.muted))
                        }
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(on ? AnyShapeStyle(LinearGradient(colors: [RiverPalette.lakeEdge, Theme.water], startPoint: .top, endPoint: .bottom))
                                       : AnyShapeStyle(Color.white.opacity(0.05)), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(on ? 0 : 0.07), lineWidth: 1))
                        .foregroundStyle(on ? .black : .white)
                        .opacity(total == nil && d > today && !on ? 0.6 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dayLabel(d, posted: total != nil))
                }
            }
            .contentShape(Rectangle())
            // Swipe the day strip left for next week, right for last week.
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { g in
                guard abs(g.translation.width) > max(40, abs(g.translation.height)) else { return }
                goToWeek(weekOffset + (g.translation.width < 0 ? 1 : -1))
            })

            if let mw {
                // A day that is over can no longer change.
                let check = selected >= today ? feed.scheduleCheck(selected, now: store.now) : nil
                if let check {
                    if check.old { WarnCard(check.text) } else { Text(check.text).font(.caption).foregroundStyle(Theme.muted) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Spacing.m) {
                        VStack(spacing: Spacing.m) { chartPanel(mw: mw, day: day); ScheduleReliability(feed: feed) }
                            .frame(minWidth: 520)
                        tablePanel(mw: mw, day: day).frame(width: 380)
                    }
                    VStack(spacing: Spacing.m) { chartPanel(mw: mw, day: day); tablePanel(mw: mw, day: day); ScheduleReliability(feed: feed) }
                }
                ShareLink(item: ScheduleShare.text(damName: feed.dam.name, river: feed.dam.river, longDate: longDate(selected),
                                                   mw: mw, unitMw: feed.dam.unitMw, check: check)) {
                    Label("Share this day's schedule", systemImage: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                }
            } else {
                Panel(longDate(selected), symbol: selected > today ? "calendar.badge.clock" : "calendar") {
                    noSchedule
                }
                ScheduleReliability(feed: feed)
            }
        }
    }

    /// "384 MWh", "≥384 MWh" when some hours are missing, "none" only when SWPA gave all 24 hours and we could recheck them.
    private func dayTotal(_ total: Double?, holes: Bool, old: Bool, unit: String) -> String {
        guard let total else { return "–" }
        if total > 0 { return (holes ? "≥" : "") + Dates.whole(total) + unit }
        return holes || old ? "?" : "none"
    }

    private var weekHeader: some View {
        HStack(spacing: 8) {
            Button { goToWeek(weekOffset - 1) } label: {
                Image(systemName: "chevron.left").font(.headline).frame(width: 36, height: 32)
            }
            .disabled(weekOffset <= weekRange.lowerBound)
            .accessibilityLabel("Previous week")
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text(weekTitle).font(.system(.headline, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Text(weekRangeLabel).font(.caption).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Button { goToWeek(weekOffset + 1) } label: {
                Image(systemName: "chevron.right").font(.headline).frame(width: 36, height: 32)
                    .overlay(alignment: .topTrailing) {
                        if nextWeekPosted { Circle().fill(Theme.gen).frame(width: 7, height: 7).offset(x: -4, y: 4) }
                    }
            }
            .disabled(weekOffset >= weekRange.upperBound)
            .accessibilityLabel(nextWeekPosted ? "Next week, schedule posted" : "Next week")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.water)
    }

    /// What to say when SWPA has no schedule dated for the selected day. Never falls back to an older page.
    @ViewBuilder private var noSchedule: some View {
        if feed.schedule.isEmpty && selected >= today {
            Text("Schedule unavailable").font(.headline)
            Text("This does not mean the dam will be off. The app checks again every time it refreshes.").foregroundStyle(Theme.muted)
            WarnText(feed.dayGap(selected, now: store.now) + ".")
        } else if selected > today {
            Text("No schedule posted yet").font(.headline)
            Text("SWPA usually posts each day's schedule the day before, and posts the weekend and Monday on Friday. The app checks SWPA every time it refreshes.")
                .foregroundStyle(Theme.muted)
            WarnText(feed.dayGap(selected, now: store.now) + ".")
            Text("See the Generation tab for the hour-by-hour odds.").foregroundStyle(Theme.muted)
        } else if selected == today {
            Text("SWPA hasn't posted today's schedule yet.").font(.headline)
            Text("Check back later, or see the Generation tab for our forecast.").foregroundStyle(Theme.muted)
            WarnText(feed.dayGap(selected, now: store.now) + ".")
        } else {
            Text("No SWPA schedule saved for this day. SWPA overwrites each day's page a week later, and this app only has the days it saved.")
                .foregroundStyle(Theme.muted)
        }
    }

    private func chartPanel(mw: [Double?], day: ScheduleDay?) -> some View {
        Panel(longDate(selected), subtitle: selected > today ? "SWPA schedule, MW per hour" : "Scheduled vs. metered, MW per hour", symbol: "calendar") {
            let actual = day?.actualMwh ?? Array(repeating: nil, count: 24)
            ScheduleChart(bars: Self.bars(mw: mw, actual: actual, over: hoursOver), nowHour: selected == today ? Dates.hour(store.now) : nil)
            .frame(height: 240)
            let unread = (0..<hoursOver).filter { actual[$0] == nil }.count
            totals(mw: mw, day: day, unread: unread)
            let missing = mw.filter { $0 == nil }.count
            if missing > 0 { WarnText("\(missing) hour\(missing == 1 ? " is" : "s are") missing from this schedule. That does not mean the dam will be off.") }
            if unread > 0 { WarnText("\(unread) hour\(unread == 1 ? " has" : "s have") no metered reading (narrow grey bars). That does not mean zero.") }
            if let n = day?.versions, n > 1 {
                Text("SWPA revised this schedule \(n - 1) time(s); showing the latest.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    struct Bar: Identifiable {
        let id: String
        let x0: Double
        let x1: Double
        /// Nil draws a full-height grey block: nobody has told us this hour, so it must not look like zero.
        let v: Double?
        let series: String
    }

    /// `over` = how many of the day's hours have ended. Only those can lack a metered reading.
    static func bars(mw: [Double?], actual: [Double?], over: Int) -> [Bar] {
        var out: [Bar] = []
        for h in 0..<24 {
            let x = Double(h)
            func bar(_ id: String, _ half: Double, _ v: Double?, _ series: String) -> Bar {
                Bar(id: "\(id)\(h)", x0: x - half, x1: x + half, v: v, series: v == nil ? "Missing" : series)
            }
            out.append(bar("s", 0.42, mw[h], "SWPA schedule"))
            if actual[h] != nil || h < over { out.append(bar("a", 0.16, actual[h], "Actual (Corps)")) }
        }
        return out
    }

    private var hoursOver: Int { selected < today ? 24 : selected == today ? Dates.hour(store.now) : 0 }

    private func tablePanel(mw: [Double?], day: ScheduleDay?) -> some View {
        Panel("Hour by hour", symbol: "list.bullet") {
            header
            ForEach(0..<24, id: \.self) { h in
                row(h: h, mw: mw[h], actual: day?.actualMwh[h] ?? nil)
            }
        }
    }

    private func weekday(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "" }
        return d == today ? "TODAY" : date.formatted(Dates.style.weekday(.abbreviated)).uppercased()
    }

    private func dayNum(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "" }
        return date.formatted(Dates.style.day())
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

    private func row(h: Int, mw: Double?, actual: Double?) -> some View {
        let isNow = selected == today && h == Dates.hour(store.now)
        return HStack {
            Text(Dates.hourLabel(h)).frame(width: 56, alignment: .leading)
            Spacer()
            Text(mw.map(Dates.whole) ?? "–").frame(width: 80, alignment: .trailing)
                .foregroundStyle((mw ?? 0) > 0 ? Theme.gen : .primary)
            Text(mw.flatMap { m in feed.dam.unitMw.map { String(format: "%.1f", m / $0) } } ?? "–").frame(width: 50, alignment: .trailing)
            Text(actual.map { "\(Int($0.rounded()))" } ?? "·").frame(width: 64, alignment: .trailing)
                .foregroundStyle((actual ?? 0) >= 10 ? Theme.gen : Theme.muted)
        }
        .font(.system(.callout, design: .rounded).monospacedDigit())
        .padding(.vertical, 3).padding(.horizontal, 6)
        .background(isNow ? Theme.water.opacity(0.18) : (h % 2 == 0 ? Color.white.opacity(0.025) : .clear), in: RoundedRectangle(cornerRadius: 6))
    }

    private func totals(mw: [Double?], day: ScheduleDay?, unread: Int) -> some View {
        let metered = day?.actualMwh.compactMap { $0 } ?? []
        let act: Double? = metered.isEmpty ? nil : metered.reduce(0, +)
        return HStack {
            Text("Total").bold()
            Spacer()
            Text("\(mw.contains { $0 == nil } ? "at least " : "")\(Dates.whole(mw.compactMap { $0 }.reduce(0, +))) MWh scheduled").monospacedDigit()
            if let act { Text("· \(Int(act.rounded())) actual\(unread > 0 ? " (\(unread) h missing)" : "")").monospacedDigit().foregroundStyle(Theme.muted) }
        }
        .font(.subheadline)
    }

    private func dayLabel(_ d: String, posted: Bool) -> String {
        if posted { return longDate(d) }
        return longDate(d) + (d > today ? ", no schedule posted yet" : ", no schedule saved")
    }

    private func letter(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return "?" }
        let wd = Dates.calendar.component(.weekday, from: date)
        return ["S", "M", "T", "W", "T", "F", "S"][wd - 1]
    }

    private func longDate(_ d: String) -> String {
        guard let date = Dates.day.date(from: d) else { return d }
        return date.formatted(Dates.style.weekday(.wide).month().day())
    }
}

/// How well SWPA's schedule matched reality over the saved days.
struct ScheduleReliability: View {
    let feed: DamFeed
    var body: some View {
        // Only days with every hour, both ways: a missing hour would count as zero.
        let past = feed.schedule.filter { d in d.date < Dates.todayString() && !d.hasHoles && d.actualMwh.allSatisfy { $0 != nil } }
        let sched = past.map(\.totalMwh).reduce(0, +)
        let act = past.flatMap { $0.actualMwh.compactMap { $0 } }.reduce(0, +)
        let daysMatch = past.filter { ($0.totalMwh > 0) == ($0.actualMwh.compactMap { $0 }.reduce(0, +) >= 20) }.count
        return Panel("Schedule vs. actual", subtitle: "\(past.count) days with full records", symbol: "checkmark.seal") {
            if past.isEmpty {
                Text("Builds up as the app archives schedules.").foregroundStyle(Theme.muted)
            } else {
                Text("Scheduled \(Dates.whole(sched)) MWh, actually generated \(Int(act.rounded())) MWh. The schedule called generation correctly on \(daysMatch) of \(past.count) days.")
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
        .chartForegroundStyleScale(["SWPA schedule": Theme.gen, "Actual (Corps)": RiverPalette.lakeEdge, "Missing": RiverPalette.missing])
        .chartXScale(domain: -0.5...23.5)
        .chartXAxis { xAxis }
        .chartYAxis { AxisMarks(position: .leading) }
    }

    @ChartContentBuilder private func mark(_ b: ScheduleView.Bar) -> some ChartContent {
        let x0: PlottableValue<Double> = .value("Hour", b.x0)
        let x1: PlottableValue<Double> = .value("Hour", b.x1)
        let y0: PlottableValue<Double> = .value("MW", 0.0)
        let series: PlottableValue<String> = .value("Series", b.series)
        if let v = b.v {
            let y1: PlottableValue<Double> = .value("MW", v)
            RectangleMark(xStart: x0, xEnd: x1, yStart: y0, yEnd: y1).foregroundStyle(by: series)
        } else {
            RectangleMark(xStart: x0, xEnd: x1).foregroundStyle(by: series)
        }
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
