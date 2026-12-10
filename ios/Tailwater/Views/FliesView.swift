import SwiftUI

struct FliesView: View {
    let feed: DamFeed

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Flies").font(.title2.bold())
            Text(FlyReport.draftLabel).font(.footnote).foregroundStyle(Theme.gen)
            if let r = feed.flyReport {
                if let season = r.season {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(season).font(.headline)
                        if let s = r.summary { Text(s).font(.subheadline) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                }
                FlyListCard(title: "Low water (no generation)", color: Theme.calm, items: r.lowWater ?? [])
                FlyListCard(title: "During generation", color: Theme.gen, items: r.generation ?? [])
                FlyListCard(title: "Spin / lures", color: Theme.water, items: r.spin ?? [])
                if let reg = r.regulationsNote {
                    Text(reg).font(.footnote).foregroundStyle(Theme.muted)
                }
                if let srcs = r.sources, !srcs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sources").font(.headline)
                        ForEach(srcs) { s in
                            if let u = s.url, let url = URL(string: u) {
                                Link(destination: url) { sourceLabel(s) }
                            } else {
                                sourceLabel(s).foregroundStyle(Theme.muted)
                            }
                        }
                        if let up = r.updated { Text("List updated \(up)").font(.caption).foregroundStyle(Theme.muted) }
                    }
                }
            } else if !feed.topFlies.isEmpty {
                FlyListCard(title: "This season", color: Theme.calm,
                            items: feed.topFlies.map { FlyItem(name: $0.name, size: nil, note: $0.note, src: nil) })
            } else {
                Text("No fly list in the feed yet.").foregroundStyle(Theme.muted)
            }
        }
    }

    private func sourceLabel(_ s: FlySource) -> some View {
        Text(s.name + (s.date.map { " (\($0))" } ?? "")).font(.footnote)
    }
}

struct FlyListCard: View {
    let title: String
    let color: Color
    let items: [FlyItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).foregroundStyle(color)
                ForEach(items) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.label).font(.body.weight(.semibold))
                        if let n = f.note, !n.isEmpty { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
