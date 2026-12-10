import SwiftUI

/// Where a home card leads: the full dam screen when there is a live feed, otherwise map/regulations/research.
enum RiverRoute: Hashable {
    case dam(DamSummary)
    case riverOnly(id: String, title: String)
}

struct DamListView: View {
    @Environment(FeedStore.self) private var store
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if case .failed(let msg) = store.state {
                        Label(msg, systemImage: "wifi.exclamationmark")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Text("Arkansas trout tailwaters").font(.subheadline).foregroundStyle(Theme.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16)], spacing: 16) {
                        ForEach(Rivers.fishingIds, id: \.self) { id in
                            NavigationLink(value: route(id)) { RiverCard(id: id, feed: store.feeds[id]) }
                                .buttonStyle(.plain)
                        }
                    }
                    if store.index == nil && store.state == .loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 20)
                    }
                    StatusKey().padding(.top, 4)
                }
                .padding()
            }
            .background(Theme.bg)
            .navigationTitle("Tailwaters")
            .navigationDestination(for: RiverRoute.self) { r in
                switch r {
                case .dam(let d): DamView(damId: d.id, title: d.name)
                case .riverOnly(let id, let title): RiverOnlyView(id: id, title: title)
                }
            }
            .toolbar {
                Button { showAbout = true } label: { Image(systemName: "info.circle") }
            }
            .refreshable { await store.refreshAll() }
            .task { await store.loadFishing() }
            .sheet(isPresented: $showAbout) { AboutView() }
        }
    }

    private func route(_ id: String) -> RiverRoute {
        if let d = store.index?.dams.first(where: { $0.id == id }) { return .dam(d) }
        return .riverOnly(id: id, title: RiverMap.load(id)?.name ?? id)
    }
}

/// Home card: the river's own outline (lake + tailwater) with live status laid over it.
private struct RiverCard: View {
    let id: String
    let feed: DamFeed?

    var body: some View {
        let map = RiverMap.load(id)
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.06, green: 0.12, blue: 0.18), Theme.card], startPoint: .topTrailing, endPoint: .bottomLeading)
            if let map {
                RiverOutline(map: map, lineWidth: 2.5)
                    .padding(.leading, 120).padding(.vertical, 10).padding(.trailing, 10)
                    .opacity(0.95)
            }
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(map?.river ?? id).font(.title3.bold())
                    Text("\(map?.name ?? "") Dam").font(.subheadline).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                if let feed {
                    let s = feed.genStatus
                    Label(s.label, systemImage: s.symbol)
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(s.color.opacity(0.22), in: Capsule())
                        .foregroundStyle(s.color)
                    HStack(spacing: 14) {
                        if let cfs = feed.current.releaseCfs {
                            MiniStat(label: "Release", value: "\(Int(cfs).formatted()) cfs")
                        }
                        if let ft = feed.current.lakeFt {
                            MiniStat(label: "Lake", value: String(format: "%.1f ft", ft))
                        }
                    }
                    if let w = feed.nextGeneration() {
                        Text("Next: \(w.summary())").font(.caption).foregroundStyle(Theme.muted)
                    }
                } else {
                    Label("Map, regulations, research", systemImage: "map")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.water.opacity(0.18), in: Capsule())
                        .foregroundStyle(Theme.water)
                    Text("Live generation coming soon").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .padding()
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke((feed?.genStatus.color ?? Theme.water).opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Wide river strip for the top of a dam screen.
struct RiverStrip: View {
    let map: RiverMap
    let status: GenStatus

    var body: some View {
        ZStack(alignment: .topLeading) {
            RiverMapCanvas(map: map, labels: false, markerSize: 7)
                .frame(height: 170)
            HStack {
                Text(map.river).font(.caption.bold())
                Spacer()
                Label("Open map", systemImage: "arrow.up.left.and.arrow.down.right").font(.caption).foregroundStyle(Theme.muted)
            }
            .padding(10)
        }
        .background(Color(red: 0.05, green: 0.07, blue: 0.10), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct StatusKey: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach([GenStatus.off, .soon, .on], id: \.label) { s in
                Label(s.short, systemImage: "circle.fill").foregroundStyle(s.color)
            }
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
    }
}

struct StatusPill: View {
    let generating: Bool
    var body: some View {
        let s: GenStatus = generating ? .on : .off
        Label(s.label, systemImage: s.symbol)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(s.color.opacity(0.22), in: Capsule())
            .foregroundStyle(s.color)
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
