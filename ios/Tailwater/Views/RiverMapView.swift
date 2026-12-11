import SwiftUI

/// Maps tab: our own zoomable river map with access points, shoals and regulation areas.
struct RiverMapView: View {
    @Environment(FeedStore.self) private var store
    @Binding var river: String
    var showPicker = true
    @State private var selected: MapPoint?
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var lastPan: CGSize = .zero
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var mapHeight: CGFloat { sizeClass == .compact ? 300 : 440 }
    #else
    private let mapHeight: CGFloat = 440
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Map").font(.title2.bold())
                Spacer()
                if showPicker { RiverPicker(river: $river) }
            }
            if let map = RiverMap.load(river) {
                mapCard(map)
                if let p = selected { PointDetail(point: p, regs: store.fishing[river]?.regulations) }
                RiverMapLegend()
                officialMaps(map)
                areaList(map)
                pointList(map)
                Text(map.note ?? "").font(.caption).foregroundStyle(Theme.muted)
                Text("River and lake outlines: \(map.geometrySource ?? "USGS National Hydrography Dataset").")
                    .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text("No map for this river yet.").foregroundStyle(Theme.muted)
            }
        }
        .onChange(of: river) { selected = nil; zoom = 1; lastZoom = 1; pan = .zero; lastPan = .zero }
    }

    private func mapCard(_ map: RiverMap) -> some View {
        GeometryReader { geo in
            RiverMapCanvas(map: map, selected: selected, zoom: zoom)
                .scaleEffect(zoom)
                .offset(pan)
                .contentShape(Rectangle())
                .onTapGesture { loc in
                    // Undo the zoom/pan to find the tapped point in map coordinates.
                    let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    let m = CGPoint(x: (loc.x - c.x - pan.width) / zoom + c.x, y: (loc.y - c.y - pan.height) / zoom + c.y)
                    withAnimation(.snappy) { selected = RiverMapCanvas.hit(map, at: m, size: geo.size, radius: 30 / zoom) }
                }
                .gesture(MagnifyGesture()
                    .onChanged { zoom = min(max(lastZoom * $0.magnification, 1), 8) }
                    .onEnded { _ in lastZoom = zoom })
                .simultaneousGesture(DragGesture(minimumDistance: 8)
                    .onChanged { pan = CGSize(width: lastPan.width + $0.translation.width, height: lastPan.height + $0.translation.height) }
                    .onEnded { _ in lastPan = pan })
        }
        .frame(height: mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .background(RiverPalette.mapBackground, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                mapButton("plus.magnifyingglass") { zoom = min(zoom * 1.6, 8); lastZoom = zoom }
                mapButton("minus.magnifyingglass") { zoom = max(zoom / 1.6, 1); lastZoom = zoom; if zoom == 1 { pan = .zero; lastPan = .zero } }
                mapButton("arrow.counterclockwise") { zoom = 1; lastZoom = 1; pan = .zero; lastPan = .zero }
            }
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Text("Pinch to zoom · tap a dot for details").font(.caption2).foregroundStyle(.white.opacity(0.7)).padding(8)
        }
    }

    private func mapButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 34, height: 34)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func officialMaps(_ map: RiverMap) -> some View {
        if let maps = map.officialMap, !maps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(maps, id: \.self) { m in
                    if let u = m.url, let url = URL(string: u) {
                        Link(destination: url) {
                            Label(m.title, systemImage: "doc.richtext").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                Text("Official maps open AGFC's own PDF.").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }

    private func areaList(_ map: RiverMap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Regulation areas").font(.headline)
            ForEach(map.areas) { a in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(a.color).frame(width: 5, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).font(.subheadline.weight(.semibold))
                        Text("About mile \(mile(a.fromMile))–\(mile(a.toMile)) below the dam\(a.note.map { ". \($0)" } ?? "")")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func pointList(_ map: RiverMap) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Access and landmarks").font(.headline).padding(.bottom, 4)
            ForEach(map.points) { p in
                Button { withAnimation(.snappy) { selected = p } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).foregroundStyle(p.color).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(.subheadline)
                            Text(p.typeLabel).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text("mi \(mile(p.mile))").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func mile(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(0...1))) }
}

/// Details for a tapped point: what it is, any rule that applies, and Apple Maps buttons.
struct PointDetail: View {
    let point: MapPoint
    let regs: Regulations?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: point.symbol).font(.title3).foregroundStyle(point.color)
                VStack(alignment: .leading) {
                    Text(point.name).font(.headline)
                    Text("\(point.typeLabel) · about mile \(point.mile.formatted(.number.precision(.fractionLength(0...1)))) below the dam")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if let n = point.note { Text(n).font(.subheadline) }
            if let name = point.regSection, let sec = regs?.sections?.first(where: { $0.name == name }) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(sec.name ?? name, systemImage: "checkmark.shield").font(.subheadline.weight(.semibold))
                    if let age = sec.age {
                        Label(age, systemImage: "figure.and.child.holdinghands")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(RiverPalette.youth)
                    }
                    ForEach(sec.rules ?? [], id: \.self) { Text("• \($0)").font(.caption) }
                }
                .padding(10)
                .background(RiverPalette.youth.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                if let u = point.appleMapsURL { Link(destination: u) { Label("Open in Maps", systemImage: "map") } }
                Spacer()
                if let u = point.directionsURL { Link(destination: u) { Label("Directions", systemImage: "car.fill") } }
            }
            .font(.subheadline.weight(.semibold))
            Text("Position \(point.approx == true ? "estimated" : "from \(point.source ?? "public data")"). Check posted signs and the official AGFC map.")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(point.color.opacity(0.5)))
    }
}

/// Detail screen for a river without a live generation feed yet: map, regulations and research.
struct RiverOnlyView: View {
    @Environment(FeedStore.self) private var store
    let id: String
    let title: String
    @State private var tab = 0
    @State private var river = ""

    var body: some View {
        let binding = Binding(get: { river.isEmpty ? id : river }, set: { river = $0 })
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("Live generation data for this dam is coming. Maps, regulations and research are ready now.", systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(Theme.muted)
                Picker("Section", selection: $tab) {
                    Text("Map").tag(0); Text("Regulations").tag(1); Text("Research").tag(2)
                }
                .pickerStyle(.segmented)
                switch tab {
                case 0: RiverMapView(river: binding)
                case 1:
                    if let r = store.fishing[binding.wrappedValue]?.regulations { RegulationsSection(regs: r) }
                    else { ProgressView() }
                default:
                    if let r = store.fishing[binding.wrappedValue]?.research {
                        ForEach(r.surveys ?? [], id: \.self) { SurveyCard(survey: $0) }
                        ForEach(r.studies ?? [], id: \.self) { StudyCard(study: $0) }
                    } else { ProgressView() }
                }
            }
            .padding()
        }
        .background(Theme.bg)
        .task { await store.loadFishing() }
        .navigationTitle(title)
    }
}
