import SwiftUI

struct ForecastView: View {
    let feed: DamFeed
    let damId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Generation outlook · next 7 days").font(.system(.title2, design: .serif).weight(.bold))
            Text("Odds of generation from 20 years of Corps records: lake level, recent generation, recent rain, season and weekday. SWPA's own schedule (Schedule tab) beats this for today once it's posted.")
                .font(.footnote).foregroundStyle(Theme.muted)
            if feed.forecast.isEmpty {
                Text("Forecast unavailable right now.").foregroundStyle(Theme.muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: Spacing.m, alignment: .top)], spacing: Spacing.m) {
                ForEach(feed.forecast) { day in
                    ForecastDayCard(day: day, rain: feed.rainForecast.first(where: { $0.date == day.date }), maxUnits: feed.dam.units)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: Spacing.m, alignment: .top)], spacing: Spacing.m) {
                if let corps = feed.usaceReleaseForecast, !corps.isEmpty {
                    CorpsReleaseCard(days: corps)
                }
                if let bt = feed.forecastMeta?.backtest {
                    AccuracyCard(bt: bt, trainedThrough: feed.forecastMeta?.trainedThrough ?? "")
                }
            }
        }
    }
}

struct ForecastDayCard: View {
    let day: ForecastDay
    let rain: RainDay?
    var maxUnits: Int = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text("\(Int((day.pGenerate * 100).rounded()))%")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(Theme.risk(day.pGenerate))
                Text("chance").font(.caption).foregroundStyle(Theme.muted)
            }
            if let lu = day.likelyUnits, lu.count == 24 {
                UnitBar(units: lu, maxUnits: maxUnits)
            } else {
                HStack(spacing: 2) {
                    ForEach(0..<24, id: \.self) { h in
                        Rectangle().fill(Theme.risk(day.hourlyP[h])).frame(height: 22)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            HStack {
                Text("12a"); Spacer(); Text("6a"); Spacer(); Text("12p"); Spacer(); Text("6p"); Spacer(); Text("12a")
            }
            .font(.system(size: 9)).foregroundStyle(Theme.muted)
            HStack {
                if let w = calmWindow { Label(w, systemImage: "figure.fishing") }
                Spacer()
                if let rain {
                    Label(String(format: "%.2f in (%d%%)", rain.rainIn, rain.pop), systemImage: "cloud.rain")
                }
            }
            .font(.caption).foregroundStyle(Theme.muted)
            if let line = unitsLine {
                Text(line).font(.subheadline.weight(.semibold))
                if let levels = day.unitHoursByLevel?.filter({ $0.hours >= 0.5 }), levels.count > 1 {
                    Text(levels.sorted { $0.units > $1.units }
                        .map { "\($0.units) unit\($0.units == 1 ? "" : "s"): \(Int($0.hours.rounded())) h" }
                        .joined(separator: " · "))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Text("Based on the recent pattern. It is often off by a few unit-hours.").font(.caption2).foregroundStyle(Theme.muted)
            } else if day.pGenerate >= 0.3 {
                Text("If they run: about \(Int(day.expectedMwh.rounded())) MWh expected").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// e.g. "Likely 2 units, 2pm–8pm (6 h)" from the unit forecast.
    private var unitsLine: String? {
        guard day.likelyUnits != nil else { return nil }
        guard let w = day.genWindow, (day.unitHours ?? 0) > 0 else { return "Likely no generation" }
        let u = "\(w.maxUnits) unit\(w.maxUnits == 1 ? "" : "s")"
        let span = "\(Dates.hourLabel(w.startHour))–\(Dates.hourLabel(w.endHour % 24))"
        let hrs = day.genHours ?? (w.endHour - w.startHour)
        let gaps = w.contiguous == false ? ", on and off" : ""
        return "Likely \(w.maxUnits > 1 ? "up to " : "")\(u), \(span) (\(hrs) h\(gaps))"
    }

    private var title: String {
        guard let d = Dates.day.date(from: day.date) else { return day.date }
        if day.date == Dates.todayString() { return "Today" }
        return d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// Longest daylight run (5am-8pm) where every hour is under 15%.
    private var calmWindow: String? {
        var best: (Int, Int)? = nil
        var start: Int? = nil
        for h in 5...20 {
            if day.hourlyP[h] < 0.15 {
                if start == nil { start = h }
                if let s = start, best == nil || (h - s) > (best!.1 - best!.0) { best = (s, h) }
            } else { start = nil }
        }
        guard let b = best, b.1 - b.0 >= 2 else { return nil }
        return "Likely calm \(Dates.hourLabel(b.0))–\(Dates.hourLabel(b.1 + 1))"
    }
}

/// 24 hourly cells; taller and brighter with more units.
struct UnitBar: View {
    let units: [Int]
    let maxUnits: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<24, id: \.self) { h in
                let u = units[h]
                let f = maxUnits > 0 ? min(1, Double(u) / Double(maxUnits)) : 0
                VStack(spacing: 1) {
                    Spacer(minLength: 0)
                    if u > 0 {
                        Text("\(u)").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.gen)
                    }
                    Rectangle()
                        .fill(u > 0 ? Theme.gen.opacity(0.45 + 0.55 * f) : Theme.muted.opacity(0.18))
                        .frame(height: u > 0 ? 8 + 22 * f : 4)
                }
            }
        }
        .frame(height: 42)
        .accessibilityLabel("Likely units by hour")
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
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

struct AccuracyCard: View {
    let bt: Backtest
    let trainedThrough: String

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
            Text("Model trained through \(trainedThrough). Rain forecasts are shown but not used by the model.")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .font(.footnote)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func pct(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
}
