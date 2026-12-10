import SwiftUI

enum DataMode: String, CaseIterable, Identifiable {
    case table = "Table", raw = "Raw JSON"
    var id: String { rawValue }
}

struct DataView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    let damId: String
    @State private var mode: DataMode = .table

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Mode", selection: $mode) {
                ForEach(DataMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Hourly, last 30 days (Central time)").font(.footnote).foregroundStyle(Theme.muted)
                Spacer()
                ShareLink(item: csv, preview: SharePreview("\(feed.dam.name) hourly.csv")) {
                    Label("CSV", systemImage: "square.and.arrow.up")
                }
                .font(.footnote)
            }

            switch mode {
            case .table: table
            case .raw:
                Text(store.rawJSON(dam: damId))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(feed.sources.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                    Text("\(k.capitalized): \(v)")
                }
                Text("Feed updated \(feed.generatedAt)")
            }
            .font(.caption2).foregroundStyle(Theme.muted)
        }
    }

    private var table: some View {
        let rows = feed.hours.reversed()
        return LazyVStack(spacing: 0) {
            HStack {
                Text("Hour").frame(width: 92, alignment: .leading)
                Text("MWh").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Turb cfs").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Spill").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Lake ft").frame(maxWidth: .infinity, alignment: .trailing)
                Text("TW ft").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption.bold()).foregroundStyle(Theme.muted).padding(.vertical, 6)
            ForEach(Array(rows)) { r in
                HStack {
                    Text(r.start.formatted(.dateTime.month(.defaultDigits).day().hour())).frame(width: 92, alignment: .leading)
                    Text(fmt(r.genMwh, 0)).frame(maxWidth: .infinity, alignment: .trailing)
                        .foregroundStyle((r.genMwh ?? 0) >= 10 ? Theme.gen : .primary)
                    Text(fmt(r.turbineCfs, 0)).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(fmt(r.spillCfs, 0)).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(fmt(r.lakeFt, 2)).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(fmt(r.tailwaterFt, 2)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption.monospacedDigit())
                .padding(.vertical, 3)
                .overlay(alignment: .bottom) { Divider().opacity(0.4) }
            }
        }
    }

    private func fmt(_ v: Double?, _ nd: Int) -> String {
        guard let v else { return "–" }
        return String(format: "%.\(nd)f", v)
    }

    private var csv: String {
        var s = feed.hourly.columns.joined(separator: ",") + "\n"
        for r in feed.hourly.rows {
            s += r.map { $0.string ?? "" }.joined(separator: ",") + "\n"
        }
        return s
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Data") {
                    Text("Generation schedules: Southwestern Power Administration (SWPA). This app saves a copy every hour because SWPA overwrites each day's schedule a week later.")
                    Text("Observed generation, releases, lake and tailwater levels: U.S. Army Corps of Engineers, Little Rock District.")
                    Text("Rain forecast: National Weather Service.")
                }
                Section("Forecast") {
                    Text("Generation is decided by SWPA based on power demand, so no forecast is exact. Odds come from a model trained on Corps records since 2006 and are checked against years it never saw; see Forecast › How good is this?")
                }
                Section("Safety") {
                    Text("Not an official SWPA or Corps product. Water can rise fast and without warning below the dam. Always watch the river, not just your phone.")
                        .foregroundStyle(Theme.gen)
                }
            }
            .navigationTitle("About")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
