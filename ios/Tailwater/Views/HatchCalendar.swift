import SwiftUI

/// Hatch calendar per river, bundled as Resources/Hatches/hatches_<id>.json (data/hatches/<id>.json).
struct HatchFile: Codable {
    struct Source: Codable, Hashable { let title: String; let url: String? }
    struct Flies: Codable, Hashable { let subsurface: String?; let emerger: String?; let surface: String? }
    struct Hatch: Codable, Hashable, Identifiable {
        var id: String { name }
        let name: String
        let kind: String?
        let months: [Int]
        let peak: [Int]?
        let size: String?
        let flies: Flies?
        let timeOfDay: String?
        let note: String?
        let sources: [String]?
        let confidence: String?
        enum CodingKeys: String, CodingKey { case name, kind, months, peak, size, flies, timeOfDay = "time_of_day", note, sources, confidence }
    }
    let river: String?
    let status: String?
    let updated: String?
    let sources: [String: Source]?
    let hatches: [Hatch]
    let waterTempNote: String?
    enum CodingKeys: String, CodingKey { case river, status, updated, sources, hatches, waterTempNote = "water_temp_note" }

    static func load(_ id: String) -> HatchFile? {
        guard let url = Bundle.main.url(forResource: "hatches_\(id)", withExtension: "json")
                ?? Bundle.main.url(forResource: "hatches_\(id)", withExtension: "json", subdirectory: "Hatches"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HatchFile.self, from: data)
    }
}

/// 12-month grid, one row per insect: shaded when active, darker at peak, this month outlined.
/// Tap a row for sizes, flies by stage, time of day and sources.
struct HatchCalendar: View {
    @Environment(FeedStore.self) private var store
    let river: String
    @State private var open: String?
    @State private var water: (river: String, at: Date, celsius: Double)?
    /// Only a reading of this river that still stands for the water now.
    private var waterNow: Double? { water.flatMap { $0.river != river || GaugeSeen($0.at, now: store.now).late ? nil : WaterTemp.f($0.celsius) } }

    private static let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        if let file = HatchFile.load(river), !file.hatches.isEmpty {
            let month = Calendar.current.component(.month, from: Date())
            let now = file.hatches.filter { $0.months.contains(month) }
            Panel("Hatch calendar", subtitle: file.status?.hasPrefix("DRAFT") == true ? "Draft · planning guide, not a forecast" : nil,
                  symbol: "ant") {
                HStack(alignment: .top, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hatching now").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
                        Text(now.isEmpty ? "Nothing listed for this month" : now.map(\.name).joined(separator: " · "))
                            .font(.system(.callout, design: .rounded).weight(.medium))
                    }
                    Spacer()
                    if let w = waterNow {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Water now").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Theme.muted)
                            Text("\(Int(w.rounded()))°F water").font(.system(.callout, design: .rounded).weight(.semibold))
                        }
                    } else if let n = file.waterTempNote {
                        Text(n).font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: 260, alignment: .trailing)
                            .multilineTextAlignment(.trailing)
                    }
                }
                // Month header
                HStack(spacing: 2) {
                    Text("").frame(width: 150, alignment: .leading)
                    ForEach(1...12, id: \.self) { m in
                        Text(Self.letters[m - 1]).font(.system(size: 10, weight: m == month ? .bold : .regular, design: .rounded))
                            .foregroundStyle(m == month ? Color.white : Theme.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(file.hatches) { h in
                    VStack(alignment: .leading, spacing: 6) {
                        Button { withAnimation(.snappy) { open = open == h.id ? nil : h.id } } label: { row(h, month: month) }
                            .buttonStyle(.plain)
                        if open == h.id { detail(h, sources: file.sources ?? [:]) }
                    }
                }
                Text("Shaded: active · darker: peak · outlined: this month. Tap an insect for sizes and flies.")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
            .task(id: "\(river)-\(store.refreshCount)") { await loadWater() }
        }
    }

    private func row(_ h: HatchFile.Hatch, month: Int) -> some View {
        HStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: open == h.id ? "chevron.down" : "chevron.right").font(.system(size: 8)).foregroundStyle(Theme.muted)
                Text(h.name).font(.system(.caption, design: .rounded).weight(.medium)).lineLimit(1)
                if let t = tag(h.confidence) {
                    Text(t).font(.system(size: 8, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.white.opacity(0.08), in: Capsule()).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 150, alignment: .leading)
            ForEach(1...12, id: \.self) { m in
                let on = h.months.contains(m), peak = h.peak?.contains(m) == true
                RoundedRectangle(cornerRadius: 3)
                    .fill(peak ? Theme.water : on ? Theme.water.opacity(0.4) : Color.white.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(m == month ? Color.white.opacity(0.8) : .clear, lineWidth: 1))
                    .frame(maxWidth: .infinity).frame(height: 16)
            }
        }
        .contentShape(Rectangle())
    }

    private func detail(_ h: HatchFile.Hatch, sources: [String: HatchFile.Source]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 14) {
                if let s = h.size { Label("Size \(s)", systemImage: "ruler").font(.caption) }
                if let t = h.timeOfDay { Label(t, systemImage: "clock").font(.caption) }
            }
            if let f = h.flies {
                if let x = f.subsurface { line("Nymph / subsurface", x) }
                if let x = f.emerger { line("Emerger", x) }
                if let x = f.surface { line("Dry / surface", x) }
            }
            if let n = h.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
            let links = (h.sources ?? []).compactMap { sources[$0] }
            if !links.isEmpty {
                HStack(spacing: 12) {
                    ForEach(links, id: \.self) { s in
                        if let u = s.url.flatMap(URL.init(string:)) {
                            Link(s.title, destination: u).font(.caption2)
                        } else {
                            Text(s.title).font(.caption2).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func line(_ label: String, _ text: String) -> some View {
        (Text(label + ": ").font(.caption.weight(.semibold)) + Text(text).font(.caption))
    }

    private func tag(_ c: String?) -> String? {
        switch c {
        case "single report": "single report"
        case "single source": "single source"
        case "general": "general"
        default: nil
        }
    }

    /// The main (first) water-temperature gauge for context; uses the shared USGS cache.
    private func loadWater() async {
        let river = river
        guard let site = WaterTempFile.load(river)?.sites.first?.usgs else { return }
        let s = try? await Task.detached(operation: { try await USGSClient.series(sites: [site], period: "P1D", params: "00010") }).value
        if let t = s?.first(where: { $0.param == "00010" })?.latest, !Task.isCancelled { water = (river, t.0, t.1) }
    }
}
