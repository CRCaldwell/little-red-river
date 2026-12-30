import SwiftUI
import Charts

/// Water temperature gauges per river with "normal for this date" bands, bundled as
/// Resources/WaterTemp/watertemp_<id>.json (built from USGS daily history by tools/build_temp_normals.py).
/// Live readings come straight from USGS (parameter 00010, °C).
struct WaterTempFile: Codable {
    struct Site: Codable, Identifiable {
        var id: String { usgs }
        let usgs: String
        let name: String
        let mile: Double?
        let years: String?
        let note: String?
        /// 365 entries of [p10, p50, p90] in °F; nil for live-only gauges.
        let normalByDoy: [[Double]?]?
        enum CodingKeys: String, CodingKey { case usgs, name, mile, years, note, normalByDoy = "normal_by_doy" }

        func normal(on d: Date) -> (lo: Double, mid: Double, hi: Double)? {
            guard let n = normalByDoy, n.count >= 365 else { return nil }
            let doy = Calendar.current.ordinality(of: .day, in: .year, for: d) ?? 1
            guard let v = n[min(doy, 365) - 1], v.count == 3 else { return nil }
            return (v[0], v[1], v[2])
        }
    }
    let river: String?
    let sites: [Site]

    static func load(_ id: String) -> WaterTempFile? {
        guard let url = Bundle.main.url(forResource: "watertemp_\(id)", withExtension: "json")
                ?? Bundle.main.url(forResource: "watertemp_\(id)", withExtension: "json", subdirectory: "WaterTemp"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WaterTempFile.self, from: data)
    }
}

enum WaterTemp {
    static func f(_ c: Double) -> Double { c * 9 / 5 + 32 }
}

/// Now-tab panel: each gauge's water temperature now, against the normal range for today, with the last
/// 7 days drawn over that band; plus the typical temperature through the year (when hatches come on).
struct WaterTempPanel: View {
    @Environment(FeedStore.self) private var store
    let damId: String
    @State private var series: [GaugeSeries] = []

    var body: some View {
        if let file = WaterTempFile.load(damId), !file.sites.isEmpty {
            Panel("Water temperature", subtitle: "In the river, by distance below the dam", symbol: "thermometer.medium") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Spacing.m, alignment: .top)], spacing: Spacing.m) {
                    ForEach(file.sites) { s in siteCard(s) }
                }
                let withNormals = file.sites.filter { $0.normalByDoy != nil }
                if !withNormals.isEmpty { yearChart(withNormals) }
                Text("Live readings are provisional. Normal range = the middle 80% of readings for this date (10th to 90th percentile).")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
            .task(id: "\(damId)-\(store.refreshCount)") {
                // USGS can take 10+ s for a week of readings: show today's first, then the week.
                // Detached so a redraw of the screen doesn't cancel the slow request.
                let ids = file.sites.map(\.usgs)
                series.removeAll { !ids.contains($0.site) } // another river's
                if let day = try? await Task.detached(operation: { try await USGSClient.series(sites: ids, period: "P1D", params: "00010") }).value, !Task.isCancelled {
                    series = day
                }
                if let week = try? await Task.detached(operation: { try await USGSClient.series(sites: ids, period: "P7D", params: "00010") }).value, !Task.isCancelled,
                   let end = week.compactMap(\.latest?.0).max(), end >= series.compactMap(\.latest?.0).max() ?? .distantPast { // it can come from another source
                    series = week
                }
            }
        }
    }

    private func siteCard(_ s: WaterTempFile.Site) -> some View {
        let pts = series.first { $0.site == s.usgs && $0.param == "00010" }?.points.map { ($0.0, WaterTemp.f($0.1)) } ?? []
        let now = pts.last?.1, seen = pts.last.map { GaugeSeen($0.0, now: store.now) }
        let normal = s.normal(on: store.now)
        let cal = Calendar.current
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.name).font(.system(.caption, design: .rounded).weight(.semibold)).foregroundStyle(Theme.muted)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(now.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("°F water").font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                if let n = normal {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Normal today \(Int(n.lo.rounded()))–\(Int(n.hi.rounded()))°").font(.caption)
                        Text(verdict(seen?.late == true ? nil : now, n)).font(.caption2).foregroundStyle(Theme.muted)
                    }
                } else {
                    Text("Live reading only. No long-term record here.").font(.caption2).foregroundStyle(Theme.muted).multilineTextAlignment(.trailing)
                }
            }
            if let seen { GaugeTime(seen: seen) }
            if pts.count > 4 {
                Chart {
                    if s.normalByDoy != nil {
                        ForEach(0..<8, id: \.self) { i in
                            let d = cal.startOfDay(for: Date().addingTimeInterval(Double(i - 7) * 86_400))
                            if let n = s.normal(on: d) {
                                AreaMark(x: .value("Day", d), yStart: .value("Low", n.lo), yEnd: .value("High", n.hi))
                                    .foregroundStyle(Theme.water.opacity(0.18))
                            }
                        }
                    }
                    ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Time", p.0), y: .value("°F", p.1)).foregroundStyle(RiverPalette.lakeEdge)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 70)
            }
        }
        .padding(12)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    private func verdict(_ now: Double?, _ n: (lo: Double, mid: Double, hi: Double)) -> String {
        guard let now else { return "Typical \(Int(n.mid.rounded()))°" }
        if now > n.hi { return "Warmer than usual (typical \(Int(n.mid.rounded()))°)" }
        if now < n.lo { return "Colder than usual (typical \(Int(n.mid.rounded()))°)" }
        return "In the normal range (typical \(Int(n.mid.rounded()))°)"
    }

    /// Typical temperature through the year at each gauge with history: shows how the river warms with
    /// distance below the dam, which is where summer hatches come off first.
    private func yearChart(_ sites: [WaterTempFile.Site]) -> some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: Date())
        let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        let today = cal.startOfDay(for: Date())
        let far = sites.max { ($0.mile ?? 0) < ($1.mile ?? 0) }
        let days = Array(stride(from: 0, to: 365, by: 3))
        return VStack(alignment: .leading, spacing: 4) {
            Text("Typical water temperature through the year, by river mile").font(.system(.subheadline, design: .rounded).weight(.semibold))
            Chart {
                if let far, let n = far.normalByDoy, n.count >= 365 {
                    ForEach(days, id: \.self) { i in
                        if let v = n[i], v.count == 3 {
                            AreaMark(x: .value("Day", cal.date(byAdding: .day, value: i, to: jan1)!),
                                     yStart: .value("Low", v[0]), yEnd: .value("High", v[2]))
                                .foregroundStyle(Theme.water.opacity(0.14))
                        }
                    }
                }
                ForEach(sites) { s in
                    if let n = s.normalByDoy, n.count >= 365 {
                        ForEach(days, id: \.self) { i in
                            if let v = n[i], v.count == 3 {
                                LineMark(x: .value("Day", cal.date(byAdding: .day, value: i, to: jan1)!), y: .value("°F", v[1]),
                                         series: .value("Gauge", s.usgs))
                                    .foregroundStyle(by: .value("Where", s.mile.map { "Mile \(Int($0.rounded()))" } ?? s.name))
                                    .interpolationMethod(.catmullRom)
                            }
                        }
                    }
                }
                RuleMark(x: .value("Today", today)).foregroundStyle(.white.opacity(0.5))
                    // Inside the plot, beside the line, so it never runs into the title above.
                    .annotation(position: .trailing, alignment: .top, spacing: 3,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text("Today").font(.caption2).foregroundStyle(Theme.muted)
                    }
            }
            .chartForegroundStyleScale(range: [RiverPalette.lakeEdge, RiverPalette.dock, RiverPalette.seasonal, RiverPalette.walkin])
            .chartXScale(domain: jan1...cal.date(byAdding: .day, value: 364, to: jan1)!)
            // Grid line every month; labels every third month so they never crowd (phones, large text).
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in AxisGridLine() }
                AxisMarks(values: .stride(by: .month, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated), collisionResolution: .greedy)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 160)
            Text("Lines: typical (median) temperature for each date. Band: normal range at the farthest gauge. Water near the dam stays cold all year and warms with distance downstream.")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding(.top, 4)
    }
}
