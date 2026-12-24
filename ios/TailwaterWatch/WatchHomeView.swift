import SwiftUI
import WidgetKit

struct WatchHomeView: View {
    @Environment(FeedStore.self) private var store
    /// Remembered between launches; also follows the river last opened on the iPhone (RiverSync).
    @AppStorage(WatchRiver.key) private var damId = WatchRiver.defaultId
    @State private var picking = false

    /// Between the status and the flow, in every state.
    private var safety: some View {
        Text(DamFeed.safetyNote).font(.caption2.weight(.semibold)).foregroundStyle(RiverPalette.warnInk)
            .fixedSize(horizontal: false, vertical: true)
    }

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
                            let st = f.genStatus(now: store.now), rel = f.releaseInfo(now: store.now)
                            let seen = f.observedText(now: store.now), caution = f.caution(now: store.now)
                            Label(st.label, systemImage: st.symbol)
                                .font(.headline)
                                .foregroundStyle(st.color)
                                .fixedSize(horizontal: false, vertical: true)
                            if !seen.isEmpty { Text(seen).font(.caption2).foregroundStyle(.secondary) }
                            if !caution.isEmpty { Text(caution).font(st.unsure ? .footnote.bold() : .caption).foregroundStyle(RiverPalette.warnInk) }
                            safety
                            if let cfs = rel.cfs {
                                Text("\(Dates.whole(cfs)) cfs release").font(.title3.monospacedDigit())
                                if !rel.sub.isEmpty { Text(rel.sub).font(.caption2).foregroundStyle(.secondary) }
                            } else {
                                Text(rel.parts).font(.caption2).foregroundStyle(.secondary)
                            }
                            if let u = f.current.unitsEquiv {
                                Text("\(String(format: "%.1f", u)) \(f.dam.units == nil ? "units" : f.dam.unitsText + " units")").font(.caption).foregroundStyle(.secondary)
                            }
                            FreshnessLabel(generatedAt: f.generatedAt.flatMap(Dates.time), compact: true)
                                .font(.caption2).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } header: { Text(f.dam.river) }

                    Section("Next generation") {
                        let next = f.nextGeneration(now: store.now)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.summary(now: store.now)).font(.headline)
                            if let w = next.window { Text(w.scheduled ? "SWPA schedule" : "Our forecast").font(.caption).foregroundStyle(.secondary) }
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
                } else if store.attempted.contains(damId) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(GenStatus.unknown.label, systemImage: GenStatus.unknown.symbol).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(DamFeed.unknownNote).font(.footnote.bold()).foregroundStyle(RiverPalette.warnInk)
                        safety
                        if case .failed(let msg) = store.state { Text(msg).font(.caption2).foregroundStyle(.secondary) }
                    }
                } else {
                    ProgressView("Loading…")
                    safety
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
        List {
            ForEach(ids, id: \.self) { id in row(id) }
            Text(DamFeed.safetyNote).font(.caption2.weight(.semibold)).foregroundStyle(RiverPalette.warnInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .navigationTitle("Rivers")
    }

    private func row(_ id: String) -> some View {
        Button { choose(id) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(WatchRiver.title(id)).font(.headline)
                    if let f = store.feeds[id] {
                        let st = f.genStatus(now: store.now), seen = f.observedText(now: store.now)
                        Label(st.short, systemImage: st.symbol).font(.caption2).foregroundStyle(st.color)
                        if !seen.isEmpty { Text(seen).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                        if st == .soon, f.nextGeneration(now: store.now).window?.from != nil, let note = f.forecastAge(now: store.now).note { Text(note).font(.caption2).foregroundStyle(RiverPalette.warnInk).fixedSize(horizontal: false, vertical: true) }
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
