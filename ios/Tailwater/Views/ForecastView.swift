import SwiftUI

struct ForecastView: View {
    let feed: DamFeed
    let damId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Next 7 days").font(.title2.bold())
            Text("Odds of generation from 20 years of Corps records: lake level, recent generation, recent rain, season and weekday. SWPA's own schedule (Schedule tab) beats this for today once it's posted.")
                .font(.footnote).foregroundStyle(Theme.muted)
            if feed.forecast.isEmpty {
                Text("Forecast unavailable right now.").foregroundStyle(Theme.muted)
            }
            ForEach(feed.forecast) { day in
                ForecastDayCard(day: day, rain: feed.rainForecast.first(where: { $0.date == day.date }))
            }
            if let bt = feed.forecastMeta?.backtest {
                AccuracyCard(bt: bt, trainedThrough: feed.forecastMeta?.trainedThrough ?? "")
            }
        }
    }
}

struct ForecastDayCard: View {
    let day: ForecastDay
    let rain: RainDay?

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
            HStack(spacing: 2) {
                ForEach(0..<24, id: \.self) { h in
                    Rectangle().fill(Theme.risk(day.hourlyP[h])).frame(height: 22)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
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
            if day.pGenerate >= 0.3 {
                Text("If they run: about \(Int(day.expectedMwh.rounded())) MWh expected").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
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
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func pct(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
}
