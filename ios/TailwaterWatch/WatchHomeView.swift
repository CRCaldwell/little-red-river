import SwiftUI
import WidgetKit

struct WatchHomeView: View {
    @Environment(FeedStore.self) private var store
    /// Remembered between launches; also follows the river last opened on the iPhone (RiverSync).
    @AppStorage(WatchRiver.key) private var damId = WatchRiver.defaultId
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { picking = true } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(WatchRiver.title(damId)).font(.headline)
                                Text("Change river").font(.caption2).foregroundStyle(WatchTheme.water)
                            }
                            Spacer()
                            Image(systemName: "arrow.left.arrow.right.circle.fill")
                                .font(.title3).foregroundStyle(WatchTheme.water)
                        }
                    }
                }
                if let f = store.feeds[damId] {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            if let map = RiverMap.load(damId) {
                                RiverOutline(map: map, lineWidth: 1.5).frame(height: 44)
                            }
                            Label(f.genStatus.label, systemImage: f.genStatus.symbol)
                                .font(.headline)
                                .foregroundStyle(f.genStatus.color)
                            if let cfs = f.current.releaseCfs {
                                Text("\(Int(cfs).formatted()) cfs release").font(.title3.monospacedDigit())
                            }
                            if let u = f.current.unitsEquiv {
                                Text(String(format: "%.1f of %d units", u, f.dam.units)).font(.caption).foregroundStyle(.secondary)
                            }
                            FreshnessLabel(generatedAt: Dates.iso.date(from: f.generatedAt), compact: true)
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    } header: { Text(f.dam.river) }

                    Section("Next generation") {
                        let live = store.liveSchedule[damId].flatMap { $0.date == Dates.todayString() ? $0.mw : nil }
                        if let w = f.nextGeneration(liveToday: live) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(w.dayLabel()) \(w.hoursLabel)").font(.headline)
                                Text(w.scheduled ? "SWPA schedule"
                                     : "Likely, \(Int(((w.probability ?? 0) * 100).rounded()))% (forecast)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("None scheduled or likely").font(.headline)
                                if let best = f.forecast.max(by: { $0.pGenerate < $1.pGenerate }), best.pGenerate > 0 {
                                    let label = GenWindow(date: best.date, startHour: 0, endHour: 0, scheduled: false, probability: nil).dayLabel()
                                    Text("Best chance: \(label), \(Int((best.pGenerate * 100).rounded()))%")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Section {
                        NavigationLink {
                            WatchFliesView(feed: f)
                        } label: {
                            Label("Recommended flies", systemImage: "leaf")
                        }
                    }

                    Section {
                        Text("Water can rise fast below the dam. Watch the river, not just your watch.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if case .failed(let msg) = store.state {
                    Text(msg).font(.footnote)
                } else {
                    ProgressView("Loading…")
                }
            }
            .navigationTitle(WatchRiver.title(damId))
            .sheet(isPresented: $picking) {
                NavigationStack {
                    WatchRiverPicker(selected: damId) { id in
                        WatchRiver.store(id)
                        damId = id
                        picking = false
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
            }
        }
    }
}

/// Every river with a live feed, with its current status, so the list itself is useful at a glance.
struct WatchRiverPicker: View {
    @Environment(FeedStore.self) private var store
    let selected: String
    let choose: (String) -> Void

    private var ids: [String] {
        let fromFeed = store.index?.dams.map(\.id) ?? []
        return fromFeed.isEmpty ? WatchRiver.ids : fromFeed
    }

    var body: some View {
        List(ids, id: \.self) { id in
            Button { choose(id) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WatchRiver.title(id)).font(.headline)
                        if let st = store.feeds[id]?.genStatus {
                            Label(st.short, systemImage: st.symbol)
                                .font(.caption2).foregroundStyle(st.color)
                        } else {
                            Text(WatchRiver.damName(id)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if id == selected {
                        Image(systemName: "checkmark").foregroundStyle(WatchTheme.water)
                    }
                }
            }
        }
        .navigationTitle("Rivers")
    }
}

struct WatchFliesView: View {
    let feed: DamFeed

    var body: some View {
        List {
            if let season = feed.flyReport?.season {
                Section { Text(feed.flyReport?.summary ?? "").font(.footnote) } header: { Text(season) }
            }
            if let low = feed.flyReport?.lowWater, !low.isEmpty {
                Section("Low water") { ForEach(low) { FlyRow(name: $0.label, note: $0.note) } }
                if let gen = feed.flyReport?.generation, !gen.isEmpty {
                    Section("Generation") { ForEach(gen) { FlyRow(name: $0.label, note: $0.note) } }
                }
            } else if !feed.topFlies.isEmpty {
                Section("This season") { ForEach(feed.topFlies, id: \.self) { FlyRow(name: $0.name, note: $0.note) } }
            } else {
                Text("No fly list in the feed yet.")
            }
            Section { Text(FlyReport.draftLabel).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Flies")
    }
}

private struct FlyRow: View {
    let name: String
    let note: String?
    var body: some View {
        VStack(alignment: .leading) {
            Text(name).font(.headline)
            if let n = note, !n.isEmpty { Text(n).font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
