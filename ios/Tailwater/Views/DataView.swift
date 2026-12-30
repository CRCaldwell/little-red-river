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
        ("Weather radar", "NOAA MRMS radar mosaic", "https://www.nssl.noaa.gov/projects/mrms/"),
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
                Text("Feed updated \(feed.generatedAt ?? "at an unknown time")").font(.caption2).foregroundStyle(Theme.muted)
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
                    Text(r.start.formatted(Dates.style.month(.defaultDigits).day().hour())).frame(width: 92, alignment: .leading)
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

    private static let purpose: [String] = [
        "Arkansas Tailwaters puts everything you need before a day on Arkansas trout water in one place: whether the dam is generating, what's scheduled, how high the lake is, and what the weather's doing. It covers the Little Red, White, North Fork and Beaver tailwaters, plus the Ouachita and Spring rivers.",
        "It pulls live data from the Southwestern Power Administration, the U.S. Army Corps of Engineers, USGS and the National Weather Service, and adds a generation outlook, river maps, hatch timing, fly suggestions and recent reports from local shops and guides.",
        "Built by an Arkansas angler for fellow anglers. No ads, no accounts, no tracking.",
    ]
    private static let safety = "Stay safe: generation schedules can change without notice, so always watch for rising water. Fishing regulations are quoted from AGFC, and AGFC's official regulations take precedence over this app."

    private static let sources: [(String, String, String)] = [
        ("Generation schedules", "Southwestern Power Administration", "https://www.energy.gov/swpa"),
        ("Generation, releases, lake and tailwater levels", "U.S. Army Corps of Engineers", "https://www.swl.usace.army.mil"),
        ("River flows and water temperature", "U.S. Geological Survey", "https://waterdata.usgs.gov"),
        ("Weather forecasts, observations and alerts", "National Weather Service", "https://www.weather.gov"),
        ("Weather radar", "NOAA MRMS radar mosaic", "https://www.nssl.noaa.gov/projects/mrms/"),
        ("Fishing regulations, maps and research", "Arkansas Game and Fish Commission", "https://www.agfc.com"),
        ("Weekly fishing report", "AGFC Arkansas Wildlife Weekly Fishing Report", "https://www.agfc.com/tag/arkansas-wildlife-fishing-report/"),
        ("Fishing reports", "Orvis Fishing Reports", "https://fishingreports.orvis.com/southeast/arkansas/little-red-river"),
        ("Fishing reports", "Flys & Guides", "https://flysandguides.com/fishing-reports/"),
        ("Maps", "Apple Maps", "https://www.apple.com/maps/"),
    ]

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(v) (build \(b))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Self.purpose, id: \.self) { Text($0) }
                        Text(version).font(.footnote).foregroundStyle(Theme.muted)
                    }

                    section("Stay safe") {
                        Text(Self.safety).foregroundStyle(Theme.gen)
                        Text("Not an official product of SWPA, the Corps of Engineers or AGFC.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }

                    section("Data sources") {
                        ForEach(Array(Self.sources.enumerated()), id: \.offset) { _, s in
                            VStack(alignment: .leading, spacing: 1) {
                                Link(s.1, destination: URL(string: s.2)!)
                                Text(s.0).font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                        Text("Generation schedules are saved every hour because SWPA overwrites each day's schedule a week later. The generation outlook starts from that schedule where a day is posted, and otherwise comes from a model trained on Corps records. It is never exact.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }

                    section("Privacy") {
                        Text("No ads, no accounts, no tracking. Your location is used only to show where you are on the river map and never leaves your device. Your saved spots are kept on your device and never sent to us; a backup of the device may include them. Directions hands the place to a maps app.")
                        Link("Privacy policy", destination: URL(string: "https://data.arkansastailwaters.com/privacy/")!)
                    }

                    section("Help and feedback") {
                        Link("Support", destination: URL(string: "https://data.arkansastailwaters.com/support/")!)
                        Link("Send feedback: CRCaldwell@CRCaldwell.net",
                             destination: URL(string: "mailto:CRCaldwell@CRCaldwell.net?subject=Arkansas%20Tailwaters%20feedback")!)
                    }

                    Text("Made in Arkansas.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding()
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("About Arkansas Tailwaters")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        // A macOS sheet sizes to its content; a bare List/ScrollView collapses to nothing without a frame.
        .frame(minWidth: 560, idealWidth: 620, minHeight: 560, idealHeight: 720)
        #endif
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}
