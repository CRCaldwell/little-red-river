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
    @State private var placing = false
    @State private var editing: FishingPin?
    @State private var editingIsNew = false
    @State private var location = LocationModel.shared
    @State private var pinStore = PinStore.shared
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var mapHeight: CGFloat { sizeClass == .compact ? 300 : 440 }
    #else
    private let mapHeight: CGFloat = 440
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Map").font(.system(.title2, design: .serif).weight(.bold))
                Spacer()
                if showPicker { RiverPicker(river: $river) }
            }
            // Reading mapsVersion redraws this screen when a newer map arrives from the server.
            let _ = store.mapsVersion
            if let map = RiverMap.load(river) {
                mapCard(map)
                locationLine(map)
                if let info = store.local[river] { KnowBeforeYouGoSection(info: info) }
                if let p = selected { PointDetail(point: p, regs: store.fishing[river]?.regulations.flatMap { $0.whole ? $0 : nil }, below: map.damTitle) }
                RiverMapLegend(map: map)
                mySpots(map)
                officialMaps(map)
                if !map.areas.isEmpty { areaList(map) }
                pointList(map)
                Text(map.note ?? "").font(.caption).foregroundStyle(Theme.muted)
                Text("River and lake outlines: \(map.geometrySource ?? "USGS National Hydrography Dataset").")
                    .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text("No map for this river yet.").foregroundStyle(Theme.muted)
            }
        }
        .onChange(of: river) { selected = nil; zoom = 1; lastZoom = 1; pan = .zero; lastPan = .zero }
        .task { await store.loadLocal() }
        .onDisappear { if location.active { location.stop() } }
        .sheet(item: $editing) { p in PinEditor(pin: p, isNew: editingIsNew) }
    }

    private func mapCard(_ map: RiverMap) -> some View {
        GeometryReader { geo in
            RiverMapCanvas(map: map, selected: selected, zoom: zoom, you: location.coord,
                           pins: pinStore.pins(for: river).map(\.coord))
                .scaleEffect(zoom)
                .offset(pan)
                .contentShape(Rectangle())
                .onTapGesture { loc in
                    // Undo the zoom/pan to find the tapped point in map coordinates.
                    let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    let m = CGPoint(x: (loc.x - c.x - pan.width) / zoom + c.x, y: (loc.y - c.y - pan.height) / zoom + c.y)
                    let proj = MapProjection(bbox: map.mapBbox, in: CGRect(origin: .zero, size: geo.size), inset: 12)
                    if placing {
                        placing = false
                        newPin(map, at: proj.coord(m))
                        return
                    }
                    // A saved spot under the tap opens it for editing.
                    if let pin = pinStore.pins(for: river).first(where: {
                        let q = proj.point($0.coord); return hypot(q.x - m.x, q.y - m.y - 12 / zoom) < 18 / zoom
                    }) {
                        editingIsNew = false; editing = pin; return
                    }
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
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                mapButton(location.active ? "location.fill" : "location", tint: location.active ? RiverPalette.you : nil,
                          help: location.active ? "Stop showing my location" : "Show where I am") {
                    location.active ? location.stop() : location.start()
                }
                mapButton(placing ? "mappin.slash" : "mappin.and.ellipse", tint: placing ? RiverPalette.pin : nil,
                          help: placing ? "Cancel" : "Save a spot: then tap the map") { placing.toggle() }
                if let here = location.coord, map.locate(here).map({ $0.meters < 1500 }) == true {
                    mapButton("plus.circle.fill", tint: RiverPalette.pin, help: "Save a spot where I am") { newPin(map, at: here) }
                }
            }
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Text(placing ? "Tap the map where you want to save a spot" : "Pinch to zoom · tap a dot for details")
                .font(.caption2.weight(placing ? .semibold : .regular))
                .foregroundStyle(placing ? RiverPalette.pin : .white.opacity(0.7)).padding(8)
        }
    }

    private func mapButton(_ symbol: String, tint: Color? = nil, help: String = "", action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 34, height: 34)
                .foregroundStyle(tint ?? .primary)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
    }

    private func newPin(_ map: RiverMap, at c: [Double]) {
        let spot = map.locate(c)
        let now = Dates.now(), feed = store.feeds[river], cur = feed?.readingForPin(now: now), lv = feed?.levels(now: now)
        editingIsNew = true
        editing = FishingPin(river: river, coord: c, name: "", notes: "", created: Date(),
                             mile: spot.flatMap { $0.meters < 1500 ? $0.mile : nil },
                             releaseCfs: cur?.releaseCfs, units: cur?.unitsEquiv, lakeFt: lv?.lakeNote.isEmpty == true ? lv?.lake : nil)
    }

    @ViewBuilder private func locationLine(_ map: RiverMap) -> some View {
        if location.active {
            HStack(spacing: 8) {
                Image(systemName: "location.fill").foregroundStyle(RiverPalette.you)
                if location.denied {
                    Text("Location is off for Arkansas Tailwaters. Turn it on in Settings > Privacy > Location Services.")
                } else if let here = location.coord, let spot = map.locate(here) {
                    if spot.meters < 1000 {
                        let place = map.nearestPlace(toMile: spot.mile).map { " · near \($0.name)" } ?? ""
                        Text("You're at about mile \(spot.mile.formatted(.number.precision(.fractionLength(1)))) below \(map.damTitle)\(place)")
                            .fontWeight(.semibold)
                    } else {
                        Text("You're \(Int((spot.meters / 1609.34).rounded()).formatted()) mi from the mapped \(map.river), so you're off this map.")
                    }
                } else {
                    Text("Finding your location…")
                }
                Spacer()
                Text("Stays on this device").font(.caption2).foregroundStyle(Theme.muted)
            }
            .font(.system(.subheadline, design: .rounded))
            .padding(12)
            .cardStyle()
        }
    }

    @ViewBuilder private func mySpots(_ map: RiverMap) -> some View {
        let mine = pinStore.pins(for: river)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("My spots", systemImage: "mappin.and.ellipse").font(.headline).foregroundStyle(.white)
                Spacer()
                Label("Private to this device", systemImage: "lock.fill").font(.caption2).foregroundStyle(Theme.muted)
            }
            if mine.isEmpty {
                Text("Tap the pin button on the map, then tap a spot to save it with your notes. When you're on the river with location on, the + button saves where you're standing.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(mine) { p in
                Button { editingIsNew = false; editing = p } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(RiverPalette.pin).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.subheadline.weight(.semibold))
                            if !p.notes.isEmpty { Text(p.notes).font(.caption).lineLimit(2) }
                            Text(p.conditionsLine).font(.caption2).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        if let m = p.mile { Text("mi \(mile(m))").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted) }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding().cardStyle()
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
                        .cardStyle()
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
                        Text("About mile \(mile(a.fromMile))–\(mile(a.toMile)) below \(RiverMap.load(river)?.damTitle ?? "the dam")\(a.note.map { ". \($0)" } ?? "")")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding().cardStyle()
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
        .padding().cardStyle()
    }

    private func mile(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(0...1))) }
}

/// Details for a tapped point: what it is, any rule that applies, and Apple Maps buttons.
struct PointDetail: View {
    let point: MapPoint
    let regs: Regulations?
    var below = "the dam"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: point.symbol).font(.title3).foregroundStyle(point.color)
                VStack(alignment: .leading) {
                    Text(point.name).font(.headline)
                    Text("\(point.typeLabel) · about mile \(point.mile.formatted(.number.precision(.fractionLength(0...1)))) below \(below)")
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
            if let u = Feedback.correctionURL(point.name) {
                Link(destination: u) { Label("Suggest a correction", systemImage: "square.and.pencil") }
                    .font(.caption.weight(.semibold))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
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
                    if store.fishing[binding.wrappedValue] != nil || store.fishingAsked { RegulationsSection(regs: store.fishing[binding.wrappedValue]?.regulations) }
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
