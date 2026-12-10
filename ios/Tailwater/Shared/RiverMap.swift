import SwiftUI

/// Bundled river map (Resources/Rivers/<dam>.json), built by tools/build_river_maps.py.
/// Geometry: USGS National Hydrography Dataset (public domain). Points: our own placement from public sources.
struct RiverMap: Codable, Identifiable {
    let id: String
    let name: String
    let river: String
    let dam: [Double]
    let bbox: [Double]
    let mapBbox: [Double]
    let riverMiles: Double?
    let lake: [[[Double]]]
    let riverLine: [[Double]]
    let creeks: [String: [[Double]]]?
    let points: [MapPoint]
    let areas: [MapArea]
    let officialMap: [LinkRef]?
    let note: String?
    let geometrySource: String?

    private static var cache: [String: RiverMap] = [:]

    static func load(_ id: String) -> RiverMap? {
        if let m = cache[id] { return m }
        let url = Bundle.main.url(forResource: id, withExtension: "json", subdirectory: "Rivers")
            ?? Bundle.main.url(forResource: id, withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(RiverMap.self, from: data) else { return nil }
        cache[id] = m
        return m
    }
}

struct MapPoint: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let type: String          // ramp, walkin, shoal, youth, landmark
    let mile: Double
    let coord: [Double]       // lon, lat
    let source: String?
    let note: String?
    let regSection: String?
    let approx: Bool?

    enum CodingKeys: String, CodingKey { case name, type, mile, coord, source, note, regSection = "reg_section", approx }

    var typeLabel: String {
        switch type {
        case "ramp": "Boat ramp"
        case "walkin": "Walk-in access"
        case "shoal": "Shoal"
        case "youth": "Youth fishing area"
        default: "Landmark"
        }
    }

    var symbol: String {
        switch type {
        case "ramp": "sailboat.fill"
        case "walkin": "figure.walk"
        case "shoal": "water.waves"
        case "youth": "figure.and.child.holdinghands"
        default: "mappin"
        }
    }

    var color: Color {
        switch type {
        case "ramp": RiverPalette.ramp
        case "walkin": RiverPalette.walkin
        case "shoal": RiverPalette.shoal
        case "youth": RiverPalette.youth
        default: .white
        }
    }

    var latitude: Double { coord[1] }
    var longitude: Double { coord[0] }

    /// Apple Maps: show the spot, or get driving directions to it.
    var appleMapsURL: URL? {
        let q = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)&q=\(q)")
    }
    var directionsURL: URL? { URL(string: "https://maps.apple.com/?daddr=\(latitude),\(longitude)&dirflg=d") }
}

struct MapArea: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let kind: String          // cr, seasonal, special, closed
    let fromMile: Double
    let toMile: Double
    let regSection: String?
    let approx: Bool?
    let note: String?
    let line: [[Double]]

    enum CodingKeys: String, CodingKey { case name, kind, fromMile, toMile, regSection = "reg_section", approx, note, line }

    var color: Color {
        switch kind {
        case "seasonal": RiverPalette.seasonal
        case "special": RiverPalette.special
        default: RiverPalette.catchRelease
        }
    }
}

/// One colour system for maps and status, shared by every app.
enum RiverPalette {
    static let lake = Color(red: 0.16, green: 0.42, blue: 0.62)
    static let lakeEdge = Color(red: 0.45, green: 0.74, blue: 0.93)
    static let river = Color(red: 0.49, green: 0.78, blue: 0.96)
    static let creek = Color(red: 0.42, green: 0.72, blue: 0.62)
    static let catchRelease = Color(red: 0.95, green: 0.36, blue: 0.40)
    static let seasonal = Color(red: 0.98, green: 0.62, blue: 0.30)
    static let special = Color(red: 0.73, green: 0.52, blue: 0.95)
    static let ramp = Color.white
    static let walkin = Color(red: 0.75, green: 0.90, blue: 1.0)
    static let shoal = Color(red: 0.55, green: 0.85, blue: 0.80)
    static let youth = Color(red: 1.0, green: 0.84, blue: 0.30)
    static let dam = Color(red: 0.98, green: 0.62, blue: 0.20)

    /// Generation status: green off, amber scheduled/likely later, red generating.
    static let statusOff = Color(red: 0.35, green: 0.78, blue: 0.50)
    static let statusSoon = Color(red: 0.98, green: 0.74, blue: 0.25)
    static let statusOn = Color(red: 0.95, green: 0.36, blue: 0.36)
}

enum GenStatus {
    case off, soon, on

    var label: String {
        switch self {
        case .off: "Not generating"
        case .soon: "Generation later today"
        case .on: "Generating"
        }
    }
    var short: String {
        switch self { case .off: "Off"; case .soon: "Later today"; case .on: "Generating" }
    }
    var color: Color {
        switch self { case .off: RiverPalette.statusOff; case .soon: RiverPalette.statusSoon; case .on: RiverPalette.statusOn }
    }
    var symbol: String {
        switch self { case .off: "checkmark.circle.fill"; case .soon: "clock.fill"; case .on: "bolt.fill" }
    }
}

extension DamFeed {
    var genStatus: GenStatus {
        if isGenerating { return .on }
        if let w = nextGeneration(), w.date == Dates.day.string(from: Date()) { return .soon }
        return .off
    }
}

/// Maps lon/lat into a rect, keeping the map's true shape (equirectangular, scaled by cos(latitude)).
struct MapProjection {
    let x0, y0, x1, y1: Double
    let k: Double
    let scale: CGFloat
    let origin: CGPoint

    init(bbox b: [Double], in rect: CGRect, inset: CGFloat = 0) {
        x0 = b[0]; y0 = b[1]; x1 = b[2]; y1 = b[3]
        k = cos((y0 + y1) / 2 * .pi / 180)
        let w = (x1 - x0) * k, h = (y1 - y0)
        let r = rect.insetBy(dx: inset, dy: inset)
        scale = min(r.width / w, r.height / h)
        origin = CGPoint(x: r.midX - CGFloat(w) * scale / 2, y: r.midY - CGFloat(h) * scale / 2)
    }

    func point(_ c: [Double]) -> CGPoint {
        CGPoint(x: origin.x + CGFloat((c[0] - x0) * k) * scale, y: origin.y + CGFloat(y1 - c[1]) * scale)
    }

    func path(_ line: [[Double]], closed: Bool = false) -> Path {
        var p = Path()
        guard let f = line.first else { return p }
        p.move(to: point(f))
        for c in line.dropFirst() { p.addLine(to: point(c)) }
        if closed { p.closeSubpath() }
        return p
    }
}

/// Small stylised outline (whole lake + tailwater) used as each river's picture and icon.
struct RiverOutline: View {
    let map: RiverMap
    var lineWidth: CGFloat = 2
    var showDam = true

    var body: some View {
        Canvas { ctx, size in
            let proj = MapProjection(bbox: map.bbox, in: CGRect(origin: .zero, size: size), inset: lineWidth * 2)
            for ring in map.lake {
                let p = proj.path(ring, closed: true)
                ctx.fill(p, with: .linearGradient(Gradient(colors: [RiverPalette.lake, RiverPalette.lake.opacity(0.75)]),
                                                  startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                ctx.stroke(p, with: .color(RiverPalette.lakeEdge.opacity(0.8)), lineWidth: max(lineWidth * 0.4, 0.5))
            }
            ctx.stroke(proj.path(map.riverLine), with: .color(RiverPalette.river),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            if showDam {
                let d = proj.point(map.dam)
                let r = lineWidth * 1.8
                ctx.fill(Path(ellipseIn: CGRect(x: d.x - r, y: d.y - r, width: r * 2, height: r * 2)), with: .color(RiverPalette.dam))
            }
        }
        .accessibilityLabel("Outline of \(map.name) lake and the \(map.river)")
    }
}

/// The detailed tailwater map: river, catch-and-release and special areas, access points and the dam.
struct RiverMapCanvas: View {
    let map: RiverMap
    var selected: MapPoint?
    var labels = true
    var labelFont: Font = .caption2
    var markerSize: CGFloat = 9
    var zoom: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let proj = MapProjection(bbox: map.mapBbox, in: CGRect(origin: .zero, size: size), inset: 12)
            for ring in map.lake {
                ctx.fill(proj.path(ring, closed: true), with: .color(RiverPalette.lake))
            }
            for (_, c) in map.creeks ?? [:] {
                ctx.stroke(proj.path(c), with: .color(RiverPalette.creek), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            let w = max(3, markerSize * 0.4) / max(zoom, 1).squareRoot()
            ctx.stroke(proj.path(map.riverLine), with: .color(RiverPalette.river.opacity(0.35)),
                       style: StrokeStyle(lineWidth: w * 2.4, lineCap: .round, lineJoin: .round))
            ctx.stroke(proj.path(map.riverLine), with: .color(RiverPalette.river),
                       style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            for a in map.areas {
                ctx.stroke(proj.path(a.line), with: .color(a.color),
                           style: StrokeStyle(lineWidth: w * 2.6, lineCap: .round, lineJoin: .round))
            }
            let dm = markerSize / max(zoom, 1).squareRoot()
            let d = proj.point(map.dam)
            let damRect = CGRect(x: d.x - dm, y: d.y - dm * 0.6, width: dm * 2, height: dm * 1.2)
            ctx.fill(Path(roundedRect: damRect, cornerRadius: 2), with: .color(RiverPalette.dam))
            // Dots first, then labels in priority order; a label is skipped if its spot is taken,
            // so busy stretches stay readable (tap a dot for its name).
            var taken: [CGRect] = []
            for p in map.points {
                let c = proj.point(p.coord)
                let r = (p == selected ? dm * 1.0 : dm * 0.62)
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                taken.append(rect)
                let circle = Path(ellipseIn: rect)
                ctx.fill(circle, with: .color(p.color))
                ctx.stroke(circle, with: .color(.black.opacity(0.6)), lineWidth: 1)
            }
            guard labels else { return }
            func label(_ text: Text, at pt: CGPoint, force: Bool = false) {
                let r = ctx.resolve(text)
                let sz = r.measure(in: CGSize(width: 400, height: 60))
                var rect = CGRect(x: pt.x, y: pt.y - sz.height / 2, width: sz.width, height: sz.height)
                if rect.maxX > size.width - 4 { rect.origin.x = pt.x - sz.width - 16 }
                guard force || !taken.contains(where: { $0.insetBy(dx: -2, dy: -1).intersects(rect) }) else { return }
                taken.append(rect)
                ctx.draw(r, in: rect)
            }
            label(Text("\(map.name) Dam").font(labelFont.bold()).foregroundStyle(RiverPalette.dam),
                  at: CGPoint(x: d.x + dm + 4, y: d.y - dm - 8), force: true)
            if let sel = selected {
                let c = proj.point(sel.coord)
                label(Text(sel.name).font(labelFont.bold()).foregroundStyle(.white), at: CGPoint(x: c.x + dm + 4, y: c.y), force: true)
            }
            let order = map.points.filter { $0 != selected && $0.type != "landmark" }
                .sorted { ($0.type == "ramp" ? 0 : 1, $0.mile) < ($1.type == "ramp" ? 0 : 1, $1.mile) }
            for p in order {
                let c = proj.point(p.coord)
                label(Text(p.name).font(labelFont).foregroundStyle(.white), at: CGPoint(x: c.x + dm * 0.62 + 4, y: c.y))
            }
        }
    }

    /// Nearest point to a tap, in the canvas's own coordinates.
    static func hit(_ map: RiverMap, at loc: CGPoint, size: CGSize, radius: CGFloat = 28) -> MapPoint? {
        let proj = MapProjection(bbox: map.mapBbox, in: CGRect(origin: .zero, size: size), inset: 12)
        let best = map.points.min { hypot(proj.point($0.coord).x - loc.x, proj.point($0.coord).y - loc.y) <
                                    hypot(proj.point($1.coord).x - loc.x, proj.point($1.coord).y - loc.y) }
        guard let best else { return nil }
        let c = proj.point(best.coord)
        return hypot(c.x - loc.x, c.y - loc.y) <= radius ? best : nil
    }
}

/// Map legend chips.
struct RiverMapLegend: View {
    var body: some View {
        let items: [(String, Color, String)] = [
            ("Catch & release", RiverPalette.catchRelease, "line.diagonal"),
            ("Seasonal C&R", RiverPalette.seasonal, "line.diagonal"),
            ("Special regs", RiverPalette.special, "line.diagonal"),
            ("Boat ramp", RiverPalette.ramp, "circle.fill"),
            ("Walk-in", RiverPalette.walkin, "circle.fill"),
            ("Shoal", RiverPalette.shoal, "circle.fill"),
            ("Youth area", RiverPalette.youth, "circle.fill"),
        ]
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.0) { item in
                Label { Text(item.0) } icon: { Image(systemName: item.2).foregroundStyle(item.1) }
                    .font(.caption)
            }
        }
    }
}
