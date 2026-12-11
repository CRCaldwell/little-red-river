import SwiftUI

/// Regulations block shown at the top of the Fishing tab.
struct RegulationsSection: View {
    let regs: Regulations

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Regulations").font(.headline)
            if let s = regs.summary { Text(s).font(.subheadline) }
            ForEach(regs.sections ?? []) { sec in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(sec.name ?? "Section").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.water)
                        if sec.youth == true {
                            Text("YOUTH").font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.gen.opacity(0.25), in: Capsule())
                                .foregroundStyle(Theme.gen)
                        }
                    }
                    if let age = sec.age {
                        Label(age, systemImage: "figure.and.child.holdinghands")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RiverPalette.youth)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(RiverPalette.youth.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if let a = sec.area { Text(a).font(.caption).foregroundStyle(Theme.muted) }
                    ForEach(sec.rules ?? [], id: \.self) { r in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                            Text(r).font(.footnote)
                        }
                    }
                    if let n = sec.notes { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }
            if let d = regs.disclaimer { Text(d).font(.caption).foregroundStyle(Theme.gen) }
            ForEach(regs.otherSources ?? [], id: \.self) { src in
                if let u = src.url, let url = URL(string: u) {
                    Link(src.title, destination: url).font(.footnote)
                }
            }
            HStack {
                if let u = regs.sourceUrl, let url = URL(string: u) {
                    Link("AGFC regulations", destination: url).font(.footnote.weight(.semibold))
                }
                Spacer()
                if let up = regs.updated { Text("Checked \(up)").font(.caption).foregroundStyle(Theme.muted) }
            }
            Text("Always confirm current rules with AGFC before fishing.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

struct ResearchView: View {
    @Environment(FeedStore.self) private var store
    let feed: DamFeed
    @Binding var river: String

    var body: some View {
        let info = store.fishing[river]
        let riverName = info?.dam.river ?? (river == feed.dam.id ? feed.dam.river : "this river")
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Research").font(.title2.bold())
                Spacer()
                RiverPicker(river: $river)
            }
            Text("Fish surveys and studies on \(riverName), summarized with links to the originals.")
                .font(.footnote).foregroundStyle(Theme.muted)
            if let r = info?.research ?? (river == feed.dam.id ? feed.research : nil) {
                if let d = r.disclaimer { Text(d).font(.caption).foregroundStyle(Theme.gen) }
                if let surveys = r.surveys, !surveys.isEmpty {
                    Text("Fish counts and surveys").font(.headline)
                    ForEach(surveys) { SurveyCard(survey: $0) }
                }
                if let studies = r.studies, !studies.isEmpty {
                    Text("Studies").font(.headline)
                    ForEach(studies) { StudyCard(study: $0) }
                }
                if let up = r.updated {
                    Text("Updated \(up)" + (r.nextReview.map { " · next check \($0)" } ?? ""))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            } else {
                Text("Research summaries for this river are coming soon.").foregroundStyle(Theme.muted)
            }
        }
    }
}

struct SurveyCard: View {
    let survey: Survey
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(survey.title ?? "Survey").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.water)
            Text([survey.org, survey.date, survey.location].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Theme.muted)
            if let m = survey.method { Text(m).font(.caption2).foregroundStyle(Theme.muted) }
            if let s = survey.summary { Text(s).font(.footnote) }
            if let counts = survey.counts, !counts.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    ForEach(counts, id: \.self) { c in
                        GridRow {
                            Text(c.species).font(.footnote)
                            Text(c.valueLabel).font(.footnote.monospacedDigit().weight(.semibold))
                            Text(c.note ?? "").font(.caption2).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            if let u = survey.url, let url = URL(string: u) {
                Link("Read the survey", destination: url).font(.footnote.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StudyCard: View {
    let study: Study
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(study.title ?? "Study").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.water)
            Text([study.org, study.date].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Theme.muted)
            if let s = study.summary { Text(s).font(.footnote) }
            ForEach(study.findings ?? [], id: \.self) { f in
                HStack(alignment: .top, spacing: 6) { Text("•"); Text(f).font(.footnote) }
            }
            if let u = study.url, let url = URL(string: u) {
                Link("Read the study", destination: url).font(.footnote.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
