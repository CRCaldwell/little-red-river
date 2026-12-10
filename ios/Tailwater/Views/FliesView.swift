import SwiftUI

struct FliesView: View {
    let feed: DamFeed

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fishing").font(.title2.bold())
            if let regs = feed.regulations {
                RegulationsSection(regs: regs)
            }
            if let items = feed.riverReport?.items, !items.isEmpty {
                RiverReportSection(items: items)
            }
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

struct RiverReportSection: View {
    let items: [RiverReportItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("River report").font(.headline)
            Text("Summaries link to the original reports").font(.caption).foregroundStyle(Theme.muted)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.source ?? "Report").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.water)
                    if let who = item.reporter {
                        Text(who + (item.date.map { " · \($0)" } ?? "")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    if let flies = item.flies, !flies.isEmpty {
                        Text(flies.map(\.label).joined(separator: ", ")).font(.footnote)
                    }
                    ForEach(item.entries ?? [], id: \.self) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            Text([e.reporter, e.date].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.muted)
                            if let f = e.fliesAndLures, !f.isEmpty { Text(f.joined(separator: ", ")).font(.footnote) }
                            if e.generationMentioned == true {
                                Text("Mentions generation").font(.caption2).foregroundStyle(Theme.gen)
                            }
                        }
                    }
                    ForEach(item.posts ?? [], id: \.self) { p in
                        if let u = p.url, let url = URL(string: u) {
                            Link(p.title, destination: url).font(.footnote)
                        } else {
                            Text(p.title).font(.footnote)
                        }
                    }
                    if let reg = item.regulationNote {
                        Text(reg).font(.caption).foregroundStyle(Theme.gen)
                    }
                    if let u = item.url, let url = URL(string: u) {
                        Link("Read full report", destination: url).font(.footnote.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}
