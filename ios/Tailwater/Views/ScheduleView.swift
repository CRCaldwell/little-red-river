import SwiftUI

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
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(week, id: \.self) { d in
                    Button { selected = d } label: {
                        Text(letter(d)).font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(d == selected ? Theme.water : Color.gray.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(d == selected ? .black : .white)
                    }
                    .accessibilityLabel(longDate(d))
                }
            }
            Text(longDate(selected)).font(.title2.bold())

            if let mw {
                header
                ForEach(0..<24, id: \.self) { h in
                    row(h: h, mw: mw[h], actual: day?.actualMwh[h] ?? nil)
                }
                totals(mw: mw, day: day)
                if let day, day.versions > 1 {
                    Text("SWPA revised this schedule \(day.versions - 1) time(s); showing the latest.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            } else {
                Text("No SWPA schedule saved for this day yet. SWPA posts each day's schedule the same morning and overwrites it a week later; this app keeps a copy.")
                    .foregroundStyle(Theme.muted)
            }
            ScheduleReliability(feed: feed)
        }
    }

    private var header: some View {
        HStack {
            Text("Time").frame(width: 56, alignment: .leading)
            Spacer()
            Text("Sched MW").frame(width: 80, alignment: .trailing)
            Text("Units").frame(width: 50, alignment: .trailing)
            Text("Actual").frame(width: 64, alignment: .trailing)
        }
        .font(.subheadline.bold()).foregroundStyle(Theme.muted)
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
        .font(.body.monospacedDigit())
        .padding(.vertical, 4)
        .foregroundStyle(isNow ? Theme.water : .primary)
        .overlay(alignment: .bottom) { Divider() }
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
        return VStack(alignment: .leading, spacing: 6) {
            Text("Schedule vs. actual (last \(past.count) days)").font(.headline)
            if past.isEmpty {
                Text("Builds up as the app archives schedules.").foregroundStyle(Theme.muted)
            } else {
                Text("Scheduled \(sched) MWh, actually generated \(Int(act.rounded())) MWh. The schedule called generation correctly on \(daysMatch) of \(past.count) days.")
                Text("Generation often starts an hour or two later and runs lighter than SWPA's plan.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }
}
