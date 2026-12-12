import SwiftUI
import UniformTypeIdentifiers

/// The hourly table as a CSV file, built only when the user actually shares it.
struct HourlyCSV: Transferable {
    let damName: String
    let hours: [HourObs]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName { "\($0.damName) hourly.csv" }
    }

    var text: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Dates.central
        f.dateFormat = "yyyy-MM-dd HH:mm"
        func n(_ v: Double?, _ nd: Int) -> String { v.map { String(format: "%.\(nd)f", $0) } ?? "" }
        var s = "time_central,generation_mwh,turbine_cfs,spill_cfs,release_cfs,lake_ft,tailwater_ft\n"
        for r in hours {
            s += [f.string(from: r.start), n(r.genMwh, 1), n(r.turbineCfs, 0), n(r.spillCfs, 0),
                  n(r.releaseCfs, 0), n(r.lakeFt, 2), n(r.tailwaterFt, 2)].joined(separator: ",") + "\n"
        }
        return s
    }
}

struct DataView: View {
    let feed: DamFeed
    let damId: String

    private static let sourceLinks: [(String, String, String)] = [
        ("Generation schedules", "Southwestern Power Administration", "https://www.energy.gov/swpa"),
        ("Generation, releases, lake and tailwater", "U.S. Army Corps of Engineers (CWMS)", "https://water.usace.army.mil"),
        ("Weather forecasts, observations and alerts", "National Weather Service", "https://www.weather.gov"),
        ("Weather radar", "RainViewer", "https://www.rainviewer.com"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Hourly, last 30 days (Central time)").font(.footnote).foregroundStyle(Theme.muted)
                Spacer()
                ShareLink(item: HourlyCSV(damName: feed.dam.name, hours: feed.hours),
                          preview: SharePreview("\(feed.dam.name) hourly.csv")) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .font(.footnote.bold())
            }

            table

            VStack(alignment: .leading, spacing: 6) {
                Text("Data sources").font(.subheadline.bold())
                ForEach(Self.sourceLinks, id: \.0) { what, who, url in
                    if let u = URL(string: url) {
                        Link(destination: u) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(who).font(.footnote)
                                Text(what).font(.caption2).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                Text("Feed updated \(feed.generatedAt)").font(.caption2).foregroundStyle(Theme.muted)
            }
            .padding(.top, 8)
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
                    Text("Generation is decided by SWPA based on power demand, so no forecast is exact. Odds come from a model trained on Corps records since 2006 and are checked against years it never saw. See Generation › How good is this?")
                }
                Section("Safety") {
                    Text("Not an official SWPA or Corps product. Water can rise fast and without warning below the dam. Always watch the river, not just your phone.")
                        .foregroundStyle(Theme.gen)
                }
            }
            .navigationTitle("About Arkansas Tailwaters")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
