import SwiftUI

struct ForecastView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Generation outlook · next 7 days").font(.system(.title2, design: .serif).weight(.bold))
            Text("Days that SWPA has posted start from its schedule. Later days are odds from 20 years of Corps records: recent generation, lake level, rain, season, weekday, and how hot or cold it is forecast to be where the power is used.")
                .font(.footnote).foregroundStyle(Theme.muted)
            ForecastNote(made: feed.generatedAt.flatMap(Dates.time), now: store.now)
            if feed.outlookDays(now: store.now).isEmpty {
                WarnText("Forecast unavailable. This does not mean the dam will be off.")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: Spacing.m, alignment: .top)], spacing: Spacing.m) {
                ForEach(feed.outlookDays(now: store.now)) { day in
                    ForecastDayCard(feed: feed, day: day, rain: feed.rain(day.date, now: store.now))
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: Spacing.m, alignment: .top)], spacing: Spacing.m) {
                let corps = feed.corpsDays(now: store.now)
                if !corps.isEmpty {
                    CorpsReleaseCard(days: corps)
                }
                if let bt = feed.forecastMeta?.backtest {
                    AccuracyCard(bt: bt, trainedThrough: feed.forecastMeta?.trainedThrough ?? "", record: feed.forecastMeta?.record?.inWords)
                }
            }
        }
    }
}

struct ForecastDayCard: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let day: ForecastDay
    let rain: RainDay?

    var body: some View {
        // Worked out from the hourly forecast itself, so a missing summary field can't turn it into "no generation".
        let units = day.likelyUnits.map { $0.map { Int($0.rounded()) } }
        let known = units.filter { $0 != nil }.count
        let on = units.indices.filter { (units[$0] ?? 0) > 0 }
        let scheduled = feed.dayHours(day.date, now: store.now).contains { ($0.mw ?? 0) > 0 }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(day.pGenerate.map(Dates.percent) ?? "–")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(RiverPalette.risk(day.pGenerate))
                Text("chance").font(.caption).foregroundStyle(Theme.muted)
            }
            if known > 0 {
                UnitBar(units: units, maxUnits: feed.dam.units ?? 2, words: day.inWords)
            } else if day.hourlyP.contains(where: { $0 != nil }) {
                HStack(spacing: 2) {
                    ForEach(0..<24, id: \.self) { h in
                        Rectangle().fill(RiverPalette.risk(day.hourlyP[h])).frame(height: 22)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.inWords)
            } else {
                WarnText("Hourly forecast unavailable.")
            }
            HStack {
                Text("12a"); Spacer(); Text("6a"); Spacer(); Text("12p"); Spacer(); Text("6p"); Spacer(); Text("12a")
            }
            .font(.system(size: 9)).foregroundStyle(Theme.muted)
            HStack {
                if let c = feed.calmHours(day.date, now: store.now) { Label("No generation scheduled \(Dates.hourLabel(c.lowerBound))–\(Dates.hourLabel(c.upperBound + 1))", systemImage: "calendar") }
                Spacer()
                if let rain {
                    Label(String(format: "%.2f in (%d%%)", rain.rainIn, rain.pop), systemImage: "cloud.rain")
                } else {
                    Text("Rain forecast unavailable")
                }
            }
            .font(.caption).foregroundStyle(Theme.muted)
            // A day that starts from the schedule already shows it, unless its hours are too small to count as a unit.
            if scheduled && (!day.fromSchedule || on.isEmpty) { WarnText("SWPA has generation scheduled this day. See the Schedule tab; it beats this forecast.") }
            if let most = on.compactMap({ units[$0] }).max() {
                Text("Likely \(most > 1 ? "up to " : "")\(NextGen.units(most)), \(NextGen.stretches(on)) (\(on.count) h)").font(.subheadline.weight(.semibold))
                let levels = Set(on.compactMap { units[$0] }).sorted(by: >)
                if levels.count > 1 {
                    Text(levels.map { n in "\(NextGen.units(n)): \(on.filter { units[$0] == n }.count) h" }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            } else if known == 24 && !scheduled {
                Text(day.noHours).font(.subheadline.weight(.semibold))
            }
            let gap = feed.dayGap(day.date, now: store.now)
            if !gap.isEmpty { WarnText(gap + ".") }
            if (1..<24).contains(known) { WarnText("Some hours are missing from this forecast.") }
            if known > 0 {
                Text(day.fromSchedule ? "From SWPA's posted schedule, which can change without notice." : "Based on the recent pattern. It is often off by a few unit-hours.").font(.caption2).foregroundStyle(Theme.muted)
            } else if let mwh = day.expectedMwh, (day.pGenerate ?? 0) >= 0.3 {
                Text("If they run: about \(Dates.whole(mwh)) MWh expected").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var title: String {
        guard let d = Dates.day.date(from: day.date) else { return day.date }
        if day.date == Dates.add(0, to: store.now) { return "Today" }
        return d.formatted(Dates.style.weekday(.wide).month(.abbreviated).day())
    }
}

/// 24 hourly cells; taller and brighter with more units. An hour we don't know is a full-height grey block.
struct UnitBar: View {
    let units: [Int?]
    let maxUnits: Double
    let words: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<24, id: \.self) { h in
                let u = units[h] ?? 0
                let f = min(1, Double(u) / max(1, maxUnits))
                VStack(spacing: 1) {
                    Spacer(minLength: 0)
                    if u > 0 {
                        Text("\(u)").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.gen)
                    }
                    Rectangle()
                        .fill(units[h] == nil ? RiverPalette.unknown.opacity(0.22) : u > 0 ? Theme.gen.opacity(0.45 + 0.55 * f) : Theme.muted.opacity(0.18))
                        .frame(height: units[h] == nil ? 30 : u > 0 ? 8 + 22 * f : 4)
                }
            }
        }
        .frame(height: 42)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
    }
}

/// The Corps of Engineers' own daily release forecast, labeled as theirs.
struct CorpsReleaseCard: View {
    let days: [CorpsRelease]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Corps planned release").font(.headline)
            Text("The U.S. Army Corps of Engineers' own daily release forecast, not ours.")
                .font(.caption).foregroundStyle(Theme.muted)
            ForEach(days) { d in
                HStack {
                    Text(label(d.date)).frame(width: 110, alignment: .leading)
                    Spacer()
                    Text(d.releaseCfs.map { "\(Int($0).formatted()) cfs" } ?? "–")
                    if let uh = d.approxUnitHours {
                        Text("≈ \(Int(uh.rounded())) unit-h").foregroundStyle(Theme.muted).frame(width: 80, alignment: .trailing)
                    }
                }
                .font(.footnote.monospacedDigit())
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func label(_ date: String) -> String {
        if date == Dates.todayString() { return "Today" }
        guard let d = Dates.day.date(from: date) else { return date }
        return d.formatted(Dates.style.weekday(.abbreviated).month(.abbreviated).day())
    }
}

struct AccuracyCard: View {
    let bt: Backtest
    let trainedThrough: String
    let record: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How good is this?").font(.headline)
            Text("Tested on \(bt.daysScored) days the model never saw (\(bt.testPeriod)):")
                .font(.subheadline)
            Text("• Called \"generation or not\" right on \(pct(bt.dayAccuracy)) of days, vs. \(pct(bt.dayAccuracyAlwaysYes)) for always guessing yes.")
            Text("• Ranks risky hours well (score \(String(format: "%.2f", bt.hourAuc)) where 1.0 is perfect and 0.5 is a coin flip).")
            Text("• Daily amount is rough: off by about \(Int(bt.mwhMae)) MWh on average.")
            if let t = bt.units?.byLead?["1"], let f = t.forecast?.unitHoursMae {
                let base = t.last7?.unitHoursMae ?? t.yesterday?.unitHoursMae
                Text("• Units for tomorrow: off by about \(String(format: "%.1f", f)) unit-hours a day" +
                     (base.map { " (vs. \(String(format: "%.1f", $0)) for \"same as recent days\")" } ?? "") + ".")
                if let w = t.forecast?.hourUnitsWithin1 {
                    Text("• Hour by hour, within one unit \(pct(w)) of the time.")
                }
            }
            Text("When it said…").font(.subheadline.bold()).padding(.top, 4)
            ForEach(bt.calibration) { c in
                HStack {
                    Text(c.bin).frame(width: 80, alignment: .leading)
                    Text("it happened \(pct(c.observed))").foregroundStyle(Theme.muted)
                    Spacer()
                    Text("\(c.n) days").font(.caption).foregroundStyle(Theme.muted)
                }
                .font(.caption.monospacedDigit())
            }
            Text("Trained again every week, last through \(trainedThrough). The test is of the model alone, without SWPA's schedule. Rain forecasts are shown but not used: they didn't make it better.")
                .font(.caption2).foregroundStyle(Theme.muted)
            if let record { Text(record) }
        }
        .font(.footnote)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func pct(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
}
