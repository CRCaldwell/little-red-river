import SwiftUI

/// Maps tab: our own river map, drawn like a paper map, with everything on it listed below.
struct RiverMapView: View {
    @Environment(FeedStore.self) private var store
    @Binding var river: String
    var showPicker = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Map").font(.system(.title2, design: .serif).weight(.bold))
                Spacer()
                if showPicker { RiverPicker(river: $river) }
            }
            // Reading mapsVersion redraws this screen when a newer map arrives from the server.
            let _ = store.mapsVersion
            if let map = RiverMap.load(river), let scene = RiverMap.chart(river) {
                RiverMapScreen(map: map, scene: scene, day: RiverChart.riverDay(store.now)).id(river)
            } else {
                Text("Map unavailable right now.").foregroundStyle(Theme.muted)
            }
        }
        .task { await store.loadLocal() }
    }
}

/// How the map says things. Shared by the map, its card and the lists.
private enum Words {
    static func mile(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(0...1))) }
    static func tenth(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(1))) }
    static func about(_ m: Double) -> String { m < 10 ? tenth(m) : m.formatted(.number.precision(.fractionLength(0))) }
    /// "January 31"
    static func date(_ day: String) -> String {
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 2 && (1...12).contains(p[0]) ? "\(months[p[0] - 1]) \(p[1])" : day
    }
    static func reach(_ a: RiverChart.Area, _ dam: String) -> String {
        if a.toMile <= 0 { return "Below \(dam)" }
        return a.toMile < 0.1 ? "The first 100 yards below \(dam)" : "About mile \(mile(a.fromMile))–\(mile(a.toMile)) below \(dam)"
    }
    static func season(_ a: RiverChart.Area, _ day: String) -> String? {
        if a.undated { return "We could not read the dates for this rule. Treat it as in force and check AGFC." }
        return a.season.map { RiverChart.inSeason($0, day) ? "In force today, through \(date($0.to))." : "Not in force today. Starts \(date($0.from))." }
    }
    static func lower(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }
}

private struct RiverMapScreen: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let map: RiverMap
    let scene: RiverChart.Scene
    let day: String
    @State private var model: RiverMapModel
    @State private var full = false
    @State private var editing: FishingPin?
    @State private var editingIsNew = false
    @State private var location = LocationModel.shared
    @State private var pinStore = PinStore.shared
    @State private var ink = Ink.forDevice

    init(map: RiverMap, scene: RiverChart.Scene, day: String) {
        self.map = map; self.scene = scene; self.day = day
        _model = State(initialValue: RiverMapModel(river: map.id, scene: scene, day: day))
    }

    var body: some View {
        ScrollViewReader { page in
            VStack(alignment: .leading, spacing: 14) {
                if !scene.sections.isEmpty { stretches }
                closedToday
                Group {
                    if full { Color.clear } else { box.clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.1))) }
                }
                .containerRelativeFrame(.vertical) { room, _ in min(max(room * 0.72, 280), 680) }
                .id("map")
                // The card lies along the map's lower edge, which may be below the screen's when the first tap lands.
                .onChange(of: model.target) { if let t = model.target, !t.again, !full { withAnimation { page.scrollTo("map") } } }
                locationLine
                key
                if let info = store.local[map.id] { KnowBeforeYouGoSection(info: info) }
                mySpots { show($0, page) }
                officialMaps
                areaList { show($0, page) }
                PlaceList(title: "Access", rows: rows(["ramp", "walkin", "youth"])) { show($0, page) }
                PlaceList(title: "Docks and lodging", rows: rows(["dock", "lodge"])) { show($0, page) }
                PlaceList(title: "Shoals and landmarks", rows: rows(["shoal", "landmark"])) { show($0, page) }
                PlaceList(title: "Creeks", rows: creekRows) { show($0, page) }
                if let n = map.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                Text("River, lakes, creeks, roads and towns: \(scene.source ?? map.geometrySource ?? "USGS National Hydrography Dataset"). Boat ramps: AGFC access list. Some places: © OpenStreetMap contributors (ODbL) and Overture Maps Foundation.")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .onChange(of: ObjectIdentifier(scene)) { model.use(scene) }
        .onChange(of: day) { model.day = day }
        .onChange(of: store.now) { ink = .forDevice }
        .onChange(of: phase) { ink = .forDevice; pinStore.readAgain(); model.day = RiverChart.riverDay(Dates.now()) }
        .onDisappear { if location.active, !full { location.stop() } }
        #if os(iOS)
        .fullScreenCover(isPresented: $full) { whole }
        #else
        .sheet(isPresented: $full) { whole.frame(minWidth: 900, idealWidth: 1200, minHeight: 620, idealHeight: 800) }
        #endif
    }

    private var whole: some View {
        VStack(spacing: 6) { closedToday.padding(.horizontal, 8).padding(.top, 8); box; locationLine.padding(.horizontal, 8) }.background(Theme.bg)
    }

    /// From a list: the place, brought close, and the page back up to the map.
    private func show(_ c: RiverChart.Choice, _ page: ScrollViewProxy) {
        model.choose(c, closer: true)
        withAnimation { page.scrollTo("map", anchor: .top) }
    }

    // MARK: - the map

    private var box: some View {
        ZStack {
            GeometryReader { g in
                RiverMapDrawing(model: model, ink: ink, you: location.coord, pins: pinStore.pins(for: map.id).map(\.coord), offered: model.offered)
                    .onAppear { model.resize(g.size) }
                    .onChange(of: g.size) { model.resize(g.size) }
                MapTouch(model: model, onTap: tap, onHold: save(at:))
            }
        }
        .overlay(alignment: .topLeading) { NorthArrow(ink: ink) }
        .overlay(alignment: .topLeading) { saveButton }
        .overlay(alignment: .bottomLeading) { if model.choice == nil, model.offered == nil, !(model.placing && model.size.width < 500) { ScaleBar(model: model, ink: ink) } }
        .overlay(alignment: .bottomTrailing) { HintLine(model: model, ink: ink) }
        .overlay(alignment: .topTrailing) { buttons }
        .overlay(alignment: model.cardAtSide ? .bottomLeading : .bottom) { card }
        .background(ink.land)
        .clipped()
        // The rules change at midnight on the river, not a minute later.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RiverChart.untilMidnight(Dates.now()) + 0.05))
                model.day = RiverChart.riverDay(Dates.now())
            }
        }
        .task(id: model.target) {
            guard model.target != nil else { return }
            guard (try? await Task.sleep(for: .milliseconds(60))) != nil else { return }   // the card has its new height now
            model.showTarget()
        }
        .sheet(item: $editing) { p in PinEditor(pin: p, isNew: editingIsNew) }
    }

    private func tap(_ p: CGPoint) {
        if model.placing { return save(at: p) }
        if let pin = pinStore.pins(for: map.id).first(where: { q in model.screen(q.coord).map { hypot($0.x - p.x, $0.y - 14 - p.y) < 18 } ?? false }) { return edit(pin) }
        model.tap(p)
    }
    private func edit(_ pin: FishingPin) { model.close(); editingIsNew = false; editing = pin }
    private func save(at p: CGPoint) { if let g = model.ground(at: p) { newPin(scene.lonLat(g)) } }
    private func newPin(_ c: [Double]) {
        let c = c.map { ($0 * 1e5).rounded() / 1e5 }, spot = map.locate(c)
        let now = Dates.now(), feed = store.feeds[map.id], cur = feed?.readingForPin(now: now), lv = feed?.levels(now: now)
        model.placing = false; model.close()
        editingIsNew = true
        editing = FishingPin(river: map.id, coord: c, name: "", notes: "", created: Date(),
                             mile: spot.flatMap { $0.meters < 1609 ? $0.mile : nil },
                             releaseCfs: cur?.releaseCfs, units: cur?.unitsEquiv, lakeFt: lv?.lakeNote.isEmpty == true ? lv?.lake : nil)
    }

    /// On this river only, or a spot would be kept with the wrong one.
    private var here: [Double]? { location.coord.flatMap { c in map.locate(c).flatMap { $0.meters < 1609 ? c : nil } } }
    private var buttons: some View {
        ButtonColumns(rows: model.buttonRows) {
            MapButton("plus", "Zoom in") { model.zoom(1.5) }
            MapButton("minus", "Zoom out") { model.zoom(1 / 1.5) }
            MapButton("arrow.counterclockwise", "Show the whole river") { model.choose(section: 0) }
            MapButton(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", full ? "Leave full screen" : "Fill the screen") { full.toggle() }
            MapButton(location.active ? "location.fill" : "location", location.active ? "Stop showing my location" : "Show my location", on: location.active ? RiverPalette.you : nil) {
                location.active ? location.stop() : location.start()
            }
            if let here { MapButton("plus.circle.fill", "Save a spot where I am", on: RiverPalette.pin) { newPin(here) } }
        }
        .padding(10)
        .onChange(of: here != nil, initial: true) { model.buttons = here == nil ? 5 : 6 }
    }

    /// In words and never under a card: the plain pin looked like the location button.
    private var saveButton: some View {
        Button { model.placing.toggle() } label: {
            Label(model.placing ? "Now tap the map" : "Save a spot", systemImage: "mappin.and.ellipse")
                .font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 13).frame(height: 40)
                .foregroundStyle(.white)
                .background(model.placing ? RiverPalette.pin : rgb(0x1E2029, 0.92), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(model.placing ? 1 : 0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(model.placing ? "Press again to cancel" : "Then tap the map where the spot is")
        .accessibilityIdentifier("save a spot")
        .padding(.leading, model.saveX).padding(.top, 10)
    }

    @ViewBuilder private var card: some View {
        if let at = model.offered {
            let side = model.cardAtSide
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Save this spot?").font(.system(.title3, design: .serif).weight(.bold))
                    Text(map.locate(at).flatMap { $0.meters < 1609 ? "About mile \(Words.tenth($0.mile)) below \(scene.damLabel)" : nil } ?? "Off the mapped river").font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Button("Save") { newPin(at) }.buttonStyle(.borderedProminent).tint(RiverPalette.pin).accessibilityIdentifier("save this spot")
                MapButton("xmark", "Close") { model.close() }
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: side ? 330 : .infinity)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: side ? 14 : 0))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { model.card = $0 }
            .padding(side ? 12 : 0)
        } else if let c = model.choice, model.size.width > 0 {
            let side = model.cardAtSide
            let shape = UnevenRoundedRectangle(topLeadingRadius: side ? 14 : 16, bottomLeadingRadius: side ? 14 : 0, bottomTrailingRadius: side ? 14 : 0, topTrailingRadius: side ? 14 : 16)
            PlaceCard(model: model, choice: c, regs: store.fishing[map.id]?.regulations.flatMap { $0.whole ? $0 : nil }, most: model.tallestCard)
                .frame(maxWidth: side ? 330 : .infinity)
                .background(Theme.card, in: shape)
                .clipShape(shape)
                .shadow(color: .black.opacity(0.3), radius: 9, y: side ? 0 : -4)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { model.card = $0 }
                .padding(side ? 12 : 0)
        }
    }

    // MARK: - above and below the map

    private var stretches: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array((["Whole river"] + scene.sections.map(\.name)).enumerated()), id: \.offset) { i, name in
                    let on = i == model.section
                    Button { model.choose(section: i) } label: {
                        Text(name).font(.system(.subheadline, design: .rounded).weight(on ? .semibold : .regular))
                            .padding(.horizontal, 13).padding(.vertical, 8)
                            .foregroundStyle(on ? Ink.paper.text : .white.opacity(0.9))
                            .background(on ? Ink.paper.land : .white.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    /// From far out the closed water is only a speck on the map, so it is said here too.
    @ViewBuilder private var closedToday: some View {
        ForEach(RiverChart.closedNow(scene, model.day), id: \.i) { a in
            Button { model.choose(.area(a.i), closer: true) } label: {
                HStack(spacing: 10) {
                    AreaBar(kind: a.kind, height: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Closed today: \(Words.lower(Words.reach(a, scene.damLabel)))").font(.subheadline.weight(.semibold))
                        Text((a.season.map { "No fishing or wading through \(Words.date($0.to))." } ?? "We could not read its dates, so treat it as closed.") + " Tap to see the rule.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(rgb(0xA5283A)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var locationLine: some View {
        if location.active {
            HStack(spacing: 8) {
                Image(systemName: "location.fill").foregroundStyle(RiverPalette.you)
                if location.denied {
                    Text("Location is off for Arkansas Tailwaters. Turn it on in Settings > Privacy > Location Services.")
                } else if let here = location.coord, let spot = map.locate(here) {
                    if spot.meters < 1609 {
                        let place = map.nearestPlace(toMile: spot.mile).map { " · near \($0.name)" } ?? ""
                        Text("You're at about mile \(Words.tenth(spot.mile)) below \(scene.damLabel)\(place)").fontWeight(.semibold)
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

    private var key: some View {
        let types = ["ramp", "walkin", "youth", "dock", "lodge", "shoal", "landmark"].filter { t in scene.places.contains { $0.type == t && !$0.isMouth } }
        let areas = ["closed", "cr", "seasonal", "special"].filter { k in scene.areas.contains { $0.kind == k } }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 7) {
            ForEach(types + (scene.creeks.isEmpty ? [] : ["creek"]) + (scene.dam == nil ? [] : ["dam"]), id: \.self) { t in
                HStack(spacing: 6) { MapBadge(kind: t, size: 18); Text(t == "creek" ? "Creek" : MapKey.places[t] ?? t) }
            }
            ForEach(areas, id: \.self) { k in HStack(spacing: 6) { AreaBar(kind: k, width: 18, height: 6); Text(MapKey.areas[k] ?? k) } }
        }
        .font(.caption).foregroundStyle(Theme.muted)
    }

    private func mySpots(_ show: @escaping (RiverChart.Choice) -> Void) -> some View {
        let mine = pinStore.pins(for: map.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("My spots", systemImage: "mappin.and.ellipse").font(.headline).foregroundStyle(.white)
                Spacer()
                Label("Private to this device", systemImage: "lock.fill").font(.caption2).foregroundStyle(Theme.muted)
            }
            if mine.isEmpty {
                #if os(macOS)
                let how = "Click an open part of the map, or press Save a spot and click where you want it, to save a spot with your notes."
                #else
                let how = "Tap an open part of the map, or hold your finger on any part of it, to save a spot with your notes. The Save a spot button on the map works too."
                #endif
                Text("\(how) When you're on the river with location on, the + button saves where you're standing.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(mine) { p in
                Button { edit(p) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(RiverPalette.pin).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.subheadline.weight(.semibold))
                            if !p.notes.isEmpty { Text(p.notes).font(.caption).lineLimit(2) }
                            Text(p.conditionsLine).font(.caption2).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        if let m = p.mile { Text("mi \(Words.mile(m))").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted) }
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

    @ViewBuilder private var officialMaps: some View {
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

    @ViewBuilder private func areaList(_ show: @escaping (RiverChart.Choice) -> Void) -> some View {
        if !scene.areas.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Regulation areas").font(.headline)
                ForEach(scene.areas, id: \.i) { a in
                    Button { show(.area(a.i)) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            AreaBar(kind: a.kind, height: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).font(.subheadline.weight(.semibold))
                                if let s = Words.season(a, model.day) { Text(s).font(.caption) }
                                Text(Words.reach(a, scene.damLabel) + (a.note.map { ". \($0)" } ?? "")).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding().cardStyle()
        }
    }

    private func rows(_ types: Set<String>) -> [PlaceList.Row] {
        scene.places.filter { types.contains($0.type) && !$0.isMouth }.map { .init(badge: $0.shown, name: $0.name, mile: $0.mile, about: $0.estimated, choice: .place($0.name)) }
    }
    private var creekRows: [PlaceList.Row] {
        let drawn = scene.creeks.filter { $0.mile != nil }.map { PlaceList.Row(badge: "creek", name: $0.name, mile: $0.mile, about: $0.point?.estimated ?? true, choice: .creek($0.name)) }
        let others = scene.places.filter { scene.orphanMouths.contains($0.i) }.map { PlaceList.Row(badge: "creek", name: String($0.name.dropLast(" mouth".count)), mile: $0.mile, about: $0.estimated, choice: .place($0.name)) }
        return (drawn + others).sorted { ($0.mile ?? 0, $0.name) < ($1.mile ?? 0, $1.name) }
    }
}

/// The drawing itself: the ground, the names where they were placed, saved spots and the user's position.
struct RiverMapDrawing: View {
    let model: RiverMapModel
    let ink: Ink
    var you: [Double]?
    var pins: [[Double]] = []
    var offered: [Double]?

    var body: some View {
        let eye = model.eye, placed = model.placed, names = model.layout, choice = model.choice, day = model.day, ground = model.ground
        Canvas { c, size in
            guard let eye else { return }
            ground.draw(c, size, eye, chosen: choice, ink: ink, day: day)
            if let names, let placed {
                var moved = c
                moved.translateBy(x: (placed.x - eye.x) * eye.s, y: (placed.y - eye.y) * eye.s)
                names.draw(moved, ink)
            }
            func at(_ p: [Double]) -> CGPoint { let q = ground.scene.w(p[0], p[1]); return CGPoint(x: (q.x - eye.x) * eye.s + size.width / 2, y: (q.y - eye.y) * eye.s + size.height / 2) }
            for p in pins where p.count > 1 { c.mapPin(at: at(p)) }
            if let p = offered { c.mapPin(at: at(p), offered: true) }
            if let you, you.count > 1 {
                let p = at(you)
                func dot(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
                c.fill(dot(18), with: .color(RiverPalette.you.opacity(0.25))); c.fill(dot(7.5), with: .color(RiverPalette.you)); c.stroke(dot(7.5), with: .color(.white), lineWidth: 2.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(model.scene.riverName) map. The places on it are listed below.")
        .accessibilityIdentifier("river map")
    }
}

private struct NorthArrow: View {
    let ink: Ink
    var body: some View {
        VStack(spacing: 0) { Text("▲").font(.system(size: 13)); Text("N").font(.system(size: 12, weight: .bold)) }
            .foregroundStyle(ink.text).padding(.leading, 12).padding(.top, 10).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// What a tap does, or how many places need a closer look. Apart, so that only it follows every step of a pinch, not the whole page.
private struct HintLine: View {
    let model: RiverMapModel
    let ink: Ink
    var body: some View {
        if model.placing || model.choice == nil && model.offered == nil {
            let more = model.layout?.hidden ?? 0, small = model.size.width < 500, places = "\(more) more \(more == 1 ? "place" : "places")"
            let text = model.placing ? "Tap the map where you want to save a spot" : more == 0 ? "Tap a place or creek for details" : small ? "Zoom in for \(places)" : "Tap a place or creek · zoom in for \(more) more"
            Text(text).font(.system(size: 12)).foregroundStyle(ink.hintText).padding(.horizontal, 9).padding(.vertical, 3).background(ink.hint, in: Capsule())
                .padding(.horizontal, 10).padding(.vertical, 8).allowsHitTesting(false)
        }
    }
}

/// The longest round distance that fits.
private struct ScaleBar: View {
    let model: RiverMapModel
    let ink: Ink
    var body: some View {
        if let s = model.eye?.s {
            let ppm = s * RiverChart.mile, most: Double = model.size.width < 500 ? 60 : 90
            let step = [0.1, 0.25, 0.5, 1, 2, 5, 10, 20].last { $0 * ppm <= most } ?? 0.1
            HStack(spacing: 6) {
                Path { p in
                    p.move(to: CGPoint(x: 0.75, y: 0)); p.addLine(to: CGPoint(x: 0.75, y: 4.25)); p.addLine(to: CGPoint(x: step * ppm - 0.75, y: 4.25)); p.addLine(to: CGPoint(x: step * ppm - 0.75, y: 0))
                }
                .stroke(ink.text, lineWidth: 1.5).frame(width: step * ppm, height: 5)
                Text("\(step.formatted()) mi").font(.system(size: 11, weight: .semibold)).foregroundStyle(ink.text)
            }
            .padding(.leading, 12).padding(.bottom, 10).allowsHitTesting(false)
        }
    }
}

/// The map's buttons from the upper right corner down, and on in the next column to the left when there is no more room.
private struct ButtonColumns: Layout {
    let rows: Int
    private static let side = 40.0, step = 46.0
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let columns = (subviews.count + rows - 1) / rows
        return CGSize(width: Double(columns) * Self.step - 6, height: Double(min(rows, subviews.count)) * Self.step - 6)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, v) in subviews.enumerated() {
            v.place(at: CGPoint(x: bounds.maxX - Self.side - Double(i / rows) * Self.step, y: bounds.minY + Double(i % rows) * Self.step), proposal: ProposedViewSize(width: Self.side, height: Self.side))
        }
    }
}

private struct MapButton: View {
    let symbol, label: String
    let on: Color?
    let action: () -> Void
    init(_ symbol: String, _ label: String, on: Color? = nil, action: @escaping () -> Void) { self.symbol = symbol; self.label = label; self.on = on; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 40)
                .foregroundStyle(on ?? .white)
                .background(rgb(0x1E2029, 0.92), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ?? .white.opacity(0.1)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct PlaceList: View {
    struct Row { let badge, name: String; let mile: Double?; let about: Bool; let choice: RiverChart.Choice }
    let title: String
    let rows: [Row]
    let show: (RiverChart.Choice) -> Void

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).padding(.bottom, 4)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Button { show(r.choice) } label: {
                        HStack(spacing: 10) {
                            MapBadge(kind: r.badge)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.name).font(.subheadline)
                                Text((r.badge == "creek" ? "Creek mouth" : MapKey.places[r.badge] ?? r.badge) + (r.about ? " · approximate" : "")).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if let m = r.mile { Text("mi \(Words.mile(m))").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted) }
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
    }
}

/// What the map says about a place, a creek or a regulation area.
private struct PlaceCard: View {
    let model: RiverMapModel
    let choice: RiverChart.Choice
    let regs: Regulations?
    /// The tallest it may be; longer text scrolls.
    let most: CGFloat
    @State private var copied: String?
    @State private var tall: CGFloat = 0

    private var scene: RiverChart.Scene { model.scene }
    private var dam: String { scene.damLabel }
    private static let drive: Set = ["ramp", "walkin", "youth", "dock", "lodge"]

    var body: some View {
        VStack(spacing: 0) {
            edge.frame(height: 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) { content }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .id(choice)   // a new card starts at its top
            .frame(height: min(max(tall, 60), most - 4))
        }
        .foregroundStyle(.white)
    }

    private var edge: Color {
        switch choice {
        case .place(let n): return MapKey.color(scene.places.first { $0.name == n }.map { $0.isMouth ? "creek" : $0.shown } ?? "")
        case .creek: return MapKey.color("creek")
        case .area(let i): return MapKey.area(scene.areas.indices.contains(i) ? scene.areas[i].kind : "")
        }
    }

    @ViewBuilder private var content: some View {
        switch choice {
        case .place(let n): if let p = scene.places.first(where: { $0.name == n }) { place(p) }
        case .creek(let n): if let c = scene.creeks.first(where: { $0.name == n }) { creek(c) }
        case .area(let i): if scene.areas.indices.contains(i) { area(scene.areas[i]) }
        }
    }

    @ViewBuilder private func place(_ p: RiverChart.Place) -> some View {
        head(p.name, (MapKey.places[p.shown] ?? "Landmark") + (p.mile.map { " · \(p.estimated ? "about " : "")\(Words.tenth($0)) river miles below \(dam)" } ?? "")) { MapBadge(kind: p.isMouth ? "creek" : p.shown, size: 30) }
        if let n = p.note { Text(n).font(.subheadline) }
        rules(p.regSection)
        if let c = p.coord { position(c, about: p.estimated, name: p.name, type: p.type) }
        areas(p.mile)
        access(p.mile, not: p.name)
        foot((p.approx ? "Position estimated" : "\(p.estimated ? "Placed on the river by its mile, from" : "Position from") \(p.source ?? "public data")") + ". Check posted signs and the official AGFC map.", correct: p.name)
    }

    @ViewBuilder private func creek(_ c: RiverChart.Creek) -> some View {
        let mile = c.point?.mile ?? c.mile, about = c.point?.estimated ?? true
        head(c.name, (c.name.hasSuffix("River") ? "River" : "Creek") + (mile.map { " · meets the \(scene.riverName) \(about ? "about " : "")\(Words.tenth($0)) river miles below \(dam)" } ?? "")) { MapBadge(kind: "creek", size: 30) }
        if let n = c.point?.note { Text(n).font(.subheadline) }
        let facts = [c.side.map { "Comes in on the \($0) side as you face downstream." }, c.miles.map { "About \(Words.about($0)) miles long." }].compactMap { $0 }
        if !facts.isEmpty { Text(facts.joined(separator: " ")).font(.subheadline) }
        if let at = c.point?.coord ?? (mile == nil ? nil : c.pts.first.map(scene.lonLat)) { position(at, about: about, name: "\(c.name) mouth", type: "creek") }
        areas(mile)
        access(mile)
        foot("Creek line from the USGS National Hydrography Dataset. Rules on the creek can differ from the river; check AGFC before you fish it.", correct: c.name)
    }

    @ViewBuilder private func area(_ a: RiverChart.Area) -> some View {
        let kind = a.kind == "closed" ? (a.season != nil ? "Seasonal closure" : a.undated ? "Closed" : "Closed all year") : MapKey.areas[a.kind] ?? "Regulation area"
        head(a.name, "\(kind) · \(Words.lower(Words.reach(a, dam)))") { AreaBar(kind: a.kind) }
        if let s = Words.season(a, model.day) { Text(s).font(.subheadline.weight(.bold)) }
        if let n = a.note { Text(n).font(.subheadline) }
        rules(a.regSection)
        ForEach(RiverChart.otherSeasons(scene, a), id: \.i) { o in near("The same water at another time of year", o.name, nil, .area(o.i)) { AreaBar(kind: o.kind, height: 32) } }
        ForEach(RiverChart.nextTo(scene, a, model.day), id: \.i) { o in near("Right next to it, in force today", o.name, nil, .area(o.i)) { AreaBar(kind: o.kind, height: 32) } }
        access((a.fromMile + a.toMile) / 2)
        foot("Ends are approximate. The posted signs and AGFC's own map decide where the area starts and stops.", correct: nil)
    }

    // MARK: its parts

    private func head(_ title: String, _ sub: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            mark()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(sub).font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button { model.close() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(.white.opacity(0.08), in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("Close")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// AGFC's rules for this place, when the whole set of rules has arrived.
    @ViewBuilder private func rules(_ name: String?) -> some View {
        if let name, let sec = regs?.sections?.first(where: { $0.name == name }) {
            VStack(alignment: .leading, spacing: 4) {
                Label(name, systemImage: "checkmark.shield").font(.subheadline.weight(.semibold))
                if let age = sec.age { Label(age, systemImage: "figure.and.child.holdinghands").font(.caption.weight(.semibold)).foregroundStyle(RiverPalette.youth) }
                ForEach(sec.rules ?? [], id: \.self) { Text("• \($0)").font(.caption).foregroundStyle(.white.opacity(0.8)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// Coordinates to copy into a GPS unit, or to open in Maps.
    @ViewBuilder private func position(_ c: [Double], about: Bool, name: String, type: String) -> some View {
        let gps = RiverChart.gps(c)
        HStack(spacing: 8) {
            Text(about ? "GPS (approximate)" : "GPS").font(.caption).foregroundStyle(Theme.muted)
            Text(gps).font(.subheadline.weight(.semibold).monospacedDigit()).textSelection(.enabled)
            Button(copied == gps ? "Copied" : "Copy") {
                #if os(macOS)
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(gps, forType: .string)
                #else
                UIPasteboard.general.string = gps
                #endif
                copied = gps
            }
            .font(.caption.weight(.semibold)).buttonStyle(.borderless)
        }
        HStack(spacing: 18) {
            // Directions only to a place you can drive to, at a published position: a wrong or mid-river spot could send someone into the water.
            if !about, Self.drive.contains(type), let u = URL(string: "https://maps.apple.com/?daddr=\(c[1]),\(c[0])&dirflg=d") { Link(destination: u) { Label("Directions", systemImage: "car.fill") } }
            if let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: "https://maps.apple.com/?ll=\(c[1]),\(c[0])&q=\(q)") { Link(destination: u) { Label("Open in Maps", systemImage: "map") } }
        }
        .font(.subheadline.weight(.semibold))
        if about && Self.drive.contains(type) { Text("No driving directions: this position is our estimate, not a published one.").font(.caption2).foregroundStyle(Theme.muted) }
    }

    /// A line that leads to another place or regulation area.
    private func near(_ small: String, _ name: String, _ far: String?, _ to: RiverChart.Choice, @ViewBuilder mark: () -> some View) -> some View {
        let mark = mark()
        return Button { model.choose(to) } label: {
            HStack(spacing: 10) {
                mark
                VStack(alignment: .leading, spacing: 1) {
                    Text(small).font(.caption).foregroundStyle(Theme.muted)
                    Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if let far { Text(far).font(.caption).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func areas(_ mile: Double?) -> some View {
        ForEach(RiverChart.areasAt(scene, mile, model.day), id: \.area.i) { x in
            near((x.edge ? "At or near the edge of" : "Inside") + (x.area.season == nil ? "" : x.now ? ", in force today" : ", not in force today"), x.area.name, nil, .area(x.area.i)) { AreaBar(kind: x.area.kind, height: 32) }
        }
    }

    @ViewBuilder private func access(_ mile: Double?, not: String? = nil) -> some View {
        let a = RiverChart.nearestAccess(scene, mile, not: not)
        if let mile {
            ForEach([(a.up, "upstream"), (a.down, "downstream")].compactMap { p, way in p.map { (p: $0, way: way) } }, id: \.way) { x in
                near("\(MapKey.places[x.p.type] ?? "Access") \(x.way)", x.p.name, "\(Words.tenth(abs((x.p.mile ?? mile) - mile))) mi", .place(x.p.name)) { MapBadge(kind: x.p.type, size: 20) }
            }
        }
    }

    @ViewBuilder private func foot(_ text: String, correct what: String?) -> some View {
        Text(text).font(.caption2).foregroundStyle(Theme.muted)
        if let what, let u = Feedback.correctionURL(what) { Link(destination: u) { Label("Suggest a correction", systemImage: "square.and.pencil") }.font(.caption.weight(.semibold)) }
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
