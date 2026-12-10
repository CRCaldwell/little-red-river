import SwiftUI

struct DamListView: View {
    @Environment(FeedStore.self) private var store
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if case .failed(let msg) = store.state {
                        Label(msg, systemImage: "wifi.exclamationmark")
                            .font(.footnote).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(store.index?.dams ?? []) { d in
                        NavigationLink(value: d) { DamCard(summary: d, feed: store.feeds[d.id]) }
                            .buttonStyle(.plain)
                    }
                    if store.index == nil && store.state == .loading {
                        ProgressView().padding(.top, 40)
                    }
                    Text("More Arkansas tailwaters (White River, Norfork, Beaver) are coming.")
                        .font(.footnote).foregroundStyle(Theme.muted).padding(.top, 8)
                }
                .padding()
            }
            .background(Theme.bg)
            .navigationTitle("Tailwaters")
            .navigationDestination(for: DamSummary.self) { DamView(damId: $0.id, title: $0.name) }
            .toolbar {
                Button { showAbout = true } label: { Image(systemName: "info.circle") }
            }
            .refreshable { await store.refreshAll() }
            .sheet(isPresented: $showAbout) { AboutView() }
        }
    }
}

private struct DamCard: View {
    let summary: DamSummary
    let feed: DamFeed?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text(summary.name).font(.title2.bold())
                    Text(summary.river).font(.subheadline).foregroundStyle(Theme.muted)
                }
                Spacer()
                if let g = feed?.current.genMwh {
                    StatusPill(generating: g >= 10)
                }
            }
            if let c = feed?.current {
                HStack(spacing: 18) {
                    MiniStat(label: "Generation", value: c.genMwh.map { "\(Int($0.rounded())) MWh" } ?? "–")
                    MiniStat(label: "Release", value: c.releaseCfs.map { "\(Int($0).formatted()) cfs" } ?? "–")
                    MiniStat(label: "Lake", value: c.lakeFt.map { String(format: "%.2f ft", $0) } ?? "–")
                }
            }
            if let next = feed?.forecast.first(where: { $0.date > Dates.todayString() }) {
                Text("Tomorrow: \(Int((next.pGenerate * 100).rounded()))% chance of generation")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StatusPill: View {
    let generating: Bool
    var body: some View {
        Text(generating ? "Generating" : "Not generating")
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background((generating ? Theme.gen : Theme.calm).opacity(0.25), in: Capsule())
            .foregroundStyle(generating ? Theme.gen : Theme.calm)
    }
}

struct MiniStat: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.subheadline.monospacedDigit().bold())
        }
    }
}
