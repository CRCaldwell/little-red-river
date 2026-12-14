import SwiftUI

/// Maps tab: emergency contacts, rising-water timing, flow notes, safety and camping for one river.
/// Collapsed to one line by default so the map stays on top; opens with a tap.
struct KnowBeforeYouGoSection: View {
    let info: LocalInfo
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation { open.toggle() } } label: {
                HStack {
                    Label("Know before you go", systemImage: "exclamationmark.shield").font(.headline)
                    Spacer()
                    Text(open ? "Hide" : "Emergency, rising water, stocking")
                        .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                emergency
                if let s = info.safety { rising(s) }
                if let tips = info.safety?.tips, !tips.isEmpty {
                    block("Staying safe") {
                        ForEach(tips, id: \.self) { t in
                            Label(t, systemImage: "checkmark.circle").font(.subheadline)
                        }
                    }
                }
                if let camps = info.services?.camping, !camps.isEmpty { camping(camps) }
                if let st = info.stocking, let rows = st.rows, !rows.isEmpty { stocking(st, rows) }
                if let c = info.cellCoverage { block("Cell coverage") { Text(c).font(.subheadline) } }
                if let d = info.disclaimer { Text(d).font(.caption).foregroundStyle(Theme.muted) }
                if let u = Feedback.correctionURL("know before you go, \(info.river)") {
                    Link(destination: u) { Label("Know something we don't? Suggest a correction", systemImage: "square.and.pencil") }
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
    }

    private func stocking(_ st: LocalInfo.Stocking, _ rows: [LocalInfo.Stocking.Row]) -> some View {
        block(st.year.map { "Trout stocked in \(String($0))" } ?? "Trout stocked") {
            ForEach(rows) { r in
                HStack {
                    Text(r.what).font(.subheadline)
                    Spacer()
                    Text(r.count.formatted()).font(.subheadline.monospacedDigit())
                }
            }
            if let t = st.total {
                HStack {
                    Text("Total").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(t.formatted()).font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
            if let n = st.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
            if let src = st.source {
                if let u = src.url.flatMap(URL.init(string:)) {
                    Link(src.name, destination: u).font(.caption)
                } else {
                    Text(src.name).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    @ViewBuilder private var emergency: some View {
        if let e = info.emergency {
            block("Emergency") {
                callRow("Call \(e.callFirst ?? "911")", detail: e.tip, phone: e.callFirst ?? "911", symbol: "phone.fill")
                if let a = e.agfc {
                    callRow(a.name, detail: a.text, phone: a.phone, symbol: "shield.lefthalf.filled")
                }
                if let g = info.generationLine {
                    callRow(g.name, detail: g.note, phone: g.phone, symbol: "bolt.fill")
                }
                if let hs = e.hospitals, !hs.isEmpty {
                    Text("Nearest emergency rooms").font(.subheadline.weight(.semibold)).padding(.top, 4)
                    ForEach(hs) { h in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(h.name).font(.subheadline)
                            Text([h.address, h.town, h.note].compactMap { $0 }.joined(separator: ", "))
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
                if let cs = e.counties, !cs.isEmpty {
                    Text("Counties: " + cs.joined(separator: "; ")).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    @ViewBuilder private func rising(_ s: LocalInfo.Safety) -> some View {
        block("When the water rises") {
            if let rt = s.riseTimes, !rt.isEmpty {
                Text("About how long after the dam starts generating the rise reaches:").font(.caption).foregroundStyle(Theme.muted)
                ForEach(rt) { r in
                    HStack {
                        Text(r.place).font(.subheadline)
                        if let m = r.miles { Text("mile \(Int(m))").font(.caption).foregroundStyle(Theme.muted) }
                        Spacer()
                        Text(r.hoursLabel).font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }
            }
            if let n = s.riseNote { Text(n).font(.subheadline) }
            if let f = s.flowNote { Text(f).font(.subheadline) }
            let src = [s.riseSource, s.flowSource].compactMap { $0 }
            if !src.isEmpty { Text("Sources: " + src.joined(separator: " ")).font(.caption2).foregroundStyle(Theme.muted) }
        }
    }

    @ViewBuilder private func camping(_ camps: [LocalInfo.Place]) -> some View {
        block("Camping") {
            ForEach(camps) { c in
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.name).font(.subheadline.weight(.semibold))
                    if let w = c.location { Text(w).font(.caption).foregroundStyle(Theme.muted) }
                    if let n = c.note { Text(n).font(.caption) }
                    HStack(spacing: 8) {
                        if let u = Phone.url(c.phone) { pill("Call", "phone", u) }
                        if let u = c.url.flatMap(URL.init(string:)) { pill("Website", "safari", u) }
                    }
                }
            }
        }
    }

    private func callRow(_ title: String, detail: String?, phone: String?, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Theme.water).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline)
                if let d = detail { Text(d).font(.caption).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
            if let u = Phone.url(phone), let p = phone { pill(p, "phone", u) }
        }
    }

    private func pill(_ title: String, _ symbol: String, _ url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.water.opacity(0.16), in: Capsule())
        }
    }

    private func block<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.bold))
            content()
        }
    }
}
