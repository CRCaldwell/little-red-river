import SwiftUI

struct FliesView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    @Binding var river: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("River Report").font(.title2.bold())
                Spacer()
                RiverPicker(river: $river)
            }
            if let f = river == feed.dam.id ? feed : store.feeds[river] {
                feedContent(f)
            } else {
                Text("Reports for this river are loading.").font(.footnote).foregroundStyle(Theme.muted)
            }
            GuidesSection(directory: store.guides[river], riverName: store.fishing[river]?.dam.river ?? "this river")
        }
    }

    @ViewBuilder private func feedContent(_ feed: DamFeed) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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

/// Regulations for the selected river, youth areas marked with their age limits.
struct RegulationsView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    @Binding var river: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Regulations").font(.title2.bold())
                Spacer()
                RiverPicker(river: $river)
            }
            if let regs = store.fishing[river]?.regulations ?? (river == feed.dam.id ? feed.regulations : store.feeds[river]?.regulations) {
                RegulationsSection(regs: regs)
            } else {
                Text("Regulations for this river are loading or not published yet.").font(.footnote).foregroundStyle(Theme.muted)
            }
        }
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

/// Menu for choosing which of the four tailwaters the Fishing and Research tabs show.
struct RiverPicker: View {
    @Environment(FeedStore.self) private var store
    @Binding var river: String

    var body: some View {
        Picker("River", selection: $river) {
            ForEach(Rivers.fishingIds, id: \.self) { id in
                Text(store.fishing[id]?.dam.river ?? store.feeds[id]?.dam.river ?? id.replacingOccurrences(of: "_", with: " ").capitalized)
                    .tag(id)
            }
        }
        .pickerStyle(.menu)
    }
}

/// Guides, shops and lodges with link buttons. Links only, nothing embedded.
struct GuidesSection: View {
    let directory: GuideDirectory?
    let riverName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Guides & lodges").font(.headline)
            if let d = directory, !d.entries.isEmpty {
                ForEach(d.entries) { GuideCard(entry: $0) }
                if let disc = d.disclaimer {
                    Text(disc).font(.caption).foregroundStyle(Theme.muted)
                }
            } else {
                Text("No listings for \(riverName) yet.").font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct GuideCard: View {
    let entry: GuideEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: entry.symbol).font(.title3).foregroundStyle(Theme.water).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.body.weight(.semibold))
                    Text([entry.kindLabel, entry.town].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Theme.muted)
                    if let n = entry.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 0)
                if entry.verified != true {
                    Text("Unverified").font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.muted.opacity(0.18), in: Capsule())
                        .foregroundStyle(Theme.muted)
                }
            }
            #if !os(tvOS)
            FlowButtons(entry: entry)
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

#if !os(tvOS)
private struct FlowButtons: View {
    let entry: GuideEntry

    var body: some View {
        let links: [(String, String, URL)] = [
            ("Book", "calendar", entry.booking.flatMap(URL.init(string:))),
            ("Call", "phone", entry.phoneURL),
            ("Website", "safari", entry.website.flatMap(URL.init(string:))),
            ("Facebook", "f.cursive", entry.facebook.flatMap(URL.init(string:))),
            ("Instagram", "camera", entry.instagram.flatMap(URL.init(string:))),
        ].compactMap { t in t.2.map { (t.0, t.1, $0) } }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(links, id: \.0) { l in
                    Link(destination: l.2) {
                        Label(l.0, systemImage: l.1).font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.water.opacity(0.16), in: Capsule())
                    }
                }
            }
        }
    }
}
#endif
