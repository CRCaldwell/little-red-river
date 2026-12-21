import SwiftUI

struct FliesView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    @Binding var river: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("River Report").font(.system(.title2, design: .serif).weight(.bold))
                Spacer()
                RiverPicker(river: $river)
            }
            if let f = river == feed.dam.id ? feed : store.feeds[river] {
                feedContent(f)
            } else {
                Text("Reports for this river are loading.").font(.footnote).foregroundStyle(Theme.muted)
            }
            HatchCalendar(river: river)
            GuidesSection(directory: store.guides[river], riverName: store.fishing[river]?.dam.river ?? "this river")
        }
    }

    @ViewBuilder private func feedContent(_ feed: DamFeed) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let items = feed.riverReport?.items, !items.isEmpty {
                RiverReportSection(items: items)
            } else if let r = feed.riverReport {
                VStack(alignment: .leading, spacing: 4) {
                    Text("River report").font(.headline)
                    Text("No recent reports. None of our sources has posted about this river in the last \(r.maxAgeDays ?? 60) days.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .cardStyle()
            }
            if let hot = feed.flyReport?.hotFly {
                HotFlyCard(hot: hot)
            }
            Text(FlyReport.draftLabel).font(.footnote).foregroundStyle(Theme.muted)
            if let r = feed.flyReport {
                if let season = r.season {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(season).font(.headline)
                        if let s = r.summary { Text(s).font(.subheadline) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .cardStyle()
                }
                FlyListCard(title: "Low water (no generation)", color: Theme.calm, items: r.lowWater ?? [])
                FlyListCard(title: "During generation", color: Theme.gen, items: r.generation ?? [])
                FlyListCard(title: "Spin / lures", color: Theme.water, items: r.spin ?? [])
                if let also = r.alsoReported, !also.isEmpty {
                    FlyListCard(title: "Also in recent reports", color: Theme.water,
                                items: also.map(Self.reportedItem))
                }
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

    static func reportedItem(_ r: ReportedFly) -> FlyItem {
        var note: [String] = []
        if let s = r.source { note.append(s) }
        if let d = r.date { note.append(shortDate(d)) }
        return FlyItem(name: r.name, size: r.size, note: note.joined(separator: " · "), src: nil, seeIt: r.seeIt)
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
                Text("Regulations").font(.system(.title2, design: .serif).weight(.bold))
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

    static func inReportsText(_ r: InReports) -> String {
        var parts: [String] = []
        if let s = r.source { parts.append(s) }
        if let d = r.date { parts.append(shortDate(d)) }
        return parts.isEmpty ? "In reports" : "In reports: " + parts.joined(separator: ", ")
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).foregroundStyle(color)
                ForEach(items) { f in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.label).font(.body.weight(.semibold))
                            if let n = f.note, !n.isEmpty { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                            if let r = f.inReports {
                                Text(Self.inReportsText(r)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.calm)
                            }
                        }
                        Spacer(minLength: 0)
                        SeeItButton(links: f.seeIt ?? [])
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .cardStyle()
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
                        Text(([who + (item.author.map { " (\($0))" } ?? "")] + [item.date].compactMap { $0 })
                            .joined(separator: " · ")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    if let t = item.title {
                        Text(t).font(.footnote.weight(.semibold))
                    }
                    if let conds = item.conditions, !conds.isEmpty {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                            ForEach(conds, id: \.self) { c in
                                GridRow {
                                    Text(c.label).font(.caption).foregroundStyle(Theme.muted)
                                    Text(c.value).font(.footnote)
                                }
                            }
                        }
                    }
                    if let flies = item.flies, !flies.isEmpty {
                        Text(flies.map(\.label).joined(separator: ", ")).font(.footnote)
                    }
                    ForEach(item.entries ?? [], id: \.self) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            if e.reporter != item.reporter {  // a guide's own report already names him above
                                Text([e.reporter, e.date].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                            if let f = e.fliesAndLures, !f.isEmpty { Text(f.joined(separator: ", ")).font(.footnote) }
                            if e.generationMentioned == true {
                                Text("Mentions generation").font(.caption2).foregroundStyle(Theme.gen)
                            }
                        }
                    }
                    ForEach(item.posts ?? [], id: \.self) { p in
                        let label = p.title + (p.date.map { " · \($0)" } ?? "")
                        if let u = p.url, let url = URL(string: u) {
                            Link(label, destination: url).font(.footnote)
                        } else {
                            Text(label).font(.footnote)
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
                .cardStyle()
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
        .cardStyle()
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


/// "Mar 3" from "2026-03-03"; the input unchanged if it isn't a date.
func shortDate(_ iso: String) -> String {
    let p = DateFormatter(); p.dateFormat = "yyyy-MM-dd"; p.locale = Locale(identifier: "en_US_POSIX")
    guard let d = p.date(from: iso) else { return iso }
    let f = DateFormatter(); f.dateFormat = "MMM d"
    return f.string(from: d)
}

/// Opens the fly on a fly shop's own online store (photos, sizes, prices). One shop: a button; several: a menu.
struct SeeItButton: View {
    let links: [SeeIt]

    var body: some View {
        #if os(tvOS) || os(watchOS)
        EmptyView()
        #else
        if links.count == 1, let l = links.first, let url = URL(string: l.url) {
            Link(destination: url) { label }
                .accessibilityLabel("See it at \(l.shop)")
        } else if links.count > 1 {
            Menu {
                ForEach(links) { l in
                    if let url = URL(string: l.url) { Link("See it at \(l.shop)", destination: url) }
                }
            } label: { label }
        }
        #endif
    }

    private var label: some View {
        Label("See it", systemImage: "photo").font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.water.opacity(0.16), in: Capsule())
    }
}

/// The fly a guide or shop says is working right now, with who said it, when, and a link to the report.
struct HotFlyCard: View {
    let hot: HotFly

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: hot.label == "Top pick" ? "star.fill" : "flame.fill").foregroundStyle(Theme.gen)
                Text((hot.label ?? "Hot fly").uppercased())
                    .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Theme.gen)
                Spacer()
                SeeItButton(links: hot.seeIt ?? [])
            }
            Text(hot.title).font(.system(.title3, design: .serif).weight(.bold))
            if let c = hot.color, !c.isEmpty, c != "variety" { Text(c.capitalized).font(.subheadline) }
            if let w = hot.why { Text(w).font(.subheadline) }
            if let also = hot.also, !also.isEmpty {
                Text("Also: " + also.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.muted)
            }
            HStack {
                Text([hot.source, hot.date.map(shortDate)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                if let u = hot.url, let url = URL(string: u) {
                    Link("Read the report", destination: url).font(.footnote.weight(.semibold))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
        .overlay(RoundedRectangle(cornerRadius: Spacing.radius).stroke(Theme.gen.opacity(0.45), lineWidth: 1))
    }
}
