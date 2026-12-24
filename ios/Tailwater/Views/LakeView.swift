import SwiftUI
import Charts

enum LakeRange: String, CaseIterable, Identifiable {
    case month = "30 days", year = "1 year", five = "5 years", all = "All"
    var id: String { rawValue }
    var days: Int? {
        switch self { case .month: 30; case .year: 365; case .five: 1826; case .all: nil }
    }
}

/// Generation over time. Hours or days without a reading are full-height grey blocks, so a gap never looks like zero.
struct GenHistoryChart: View {
    let points: [LakePoint]
    let gaps: [LakeGap]
    let hourly: Bool

    var body: some View {
        Chart {
            ForEach(gaps) { g in
                RectangleMark(xStart: .value("Date", g.start), xEnd: .value("Date", g.end))
                    .foregroundStyle(RiverPalette.missing)
            }
            ForEach(points.filter { $0.genMwh != nil }) { p in
                BarMark(x: .value("Date", p.date, unit: hourly ? .hour : .day), y: .value("MWh", p.genMwh ?? 0))
                    .foregroundStyle(Theme.gen)
            }
        }
    }
}

struct LakeView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String
    @State private var range: LakeRange = .month

    var body: some View {
        let pts = points
        let lake = pts.filter { $0.lakeFt != nil }
        VStack(alignment: .leading, spacing: 14) {
            Picker("Range", selection: $range) {
                ForEach(LakeRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Text("\(feed.dam.name) Lake level").font(.headline)
            Chart {
                ForEach(lake) { p in
                    LineMark(x: .value("Date", p.date), y: .value("ft", p.lakeFt ?? 0)).foregroundStyle(Theme.water)
                }
                if let top = feed.dam.topConservationFt {
                    RuleMark(y: .value("Full pool", top))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text(String(format: "Full pool %.2f ft", top)).font(.caption2).foregroundStyle(Theme.muted)
                        }
                }
            }
            .chartYScale(domain: yDomain(lake.compactMap(\.lakeFt)))
            .frame(height: 220)

            Text("Generation (\(range == .month ? "hourly" : "daily") MWh)").font(.headline)
            let hourly = range == .month, gaps = LakeGap.find(pts, hourly: hourly)
            GenHistoryChart(points: pts, gaps: gaps, hourly: hourly).frame(height: 160)
            if !gaps.isEmpty { WarnText(LakeGap.text(gaps, hourly: hourly)) }

            if range != .month && store.histories[damId] == nil {
                ProgressView("Loading history…")
            }
            Text("Full pool is the top of the conservation pool. Above it, the Corps is storing flood water and generation tends to run long. Well below it, generation is mostly short peaking runs.")
                .font(.footnote).foregroundStyle(Theme.muted)
        }
        .task(id: range) { if range != .month { await store.loadHistory(dam: damId) } }
    }

    private var points: [LakePoint] {
        if range == .month {
            return feed.hours.map { LakePoint(date: $0.start, lakeFt: $0.lakeFt, genMwh: $0.genMwh) }
        }
        guard let h = store.histories[damId] else { return [] }
        let cutoff = range.days.flatMap { Dates.calendar.date(byAdding: .day, value: -$0, to: Date()) } ?? .distantPast
        return h.rows.compactMap { r in
            guard r.count >= 3, let s = r[0].string, let d = Dates.day.date(from: s), d >= cutoff else { return nil }
            return LakePoint(date: d, lakeFt: r[1].double, genMwh: r[2].double)
        }
    }

    private func yDomain(_ v: [Double]) -> ClosedRange<Double> {
        var lo = v.min() ?? 0, hi = v.max() ?? 1
        if let top = feed.dam.topConservationFt { lo = min(lo, top); hi = max(hi, top) }
        let pad = max(0.5, (hi - lo) * 0.08)
        return (lo - pad)...(hi + pad)
    }
}
