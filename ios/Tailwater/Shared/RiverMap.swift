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
    /// Smoothed shoreline for small icons (thin creek arms dropped); falls back to `lake`.
    let lakeOutline: [[[Double]]]?
    let riverLine: [[Double]]
    let creeks: [String: [[Double]]]?
    let points: [MapPoint]
    let areas: [MapArea]
    let officialMap: [LinkRef]?
    let note: String?
    let geometrySource: String?
    /// Trout waters without generation data: what to call mile 0 ("Mammoth Spring"), live gauges, links and the
    /// dams along the way. All optional so the four tailwater maps decode unchanged.
    let damLabel: String?
    let gauges: [MapGauge]?
    let links: [LinkRef]?
    let reaches: [MapReach]?
    let weatherAnchor: WeatherAnchor?

    var damTitle: String { damLabel ?? "\(name) Dam" }
    /// False for the spring-fed Spring River: its flow comes from Mammoth Spring, not from dam releases, so
    /// nothing should talk about generation or "below the dam" there.
    var isTailwater: Bool { id != "spring_river" }
    /// Where to ask the NWS for weather: the anchor when given (e.g. Carpenter Dam), else the dam.
    var weatherSite: [Double] { weatherAnchor.map { [$0.lon, $0.lat] } ?? dam }

    private static var cache: [String: RiverMap] = [:]

    /// Where FeedStore saves the server's copy (maps/<id>.json), so access points, docks and notes can change
    /// without an app update. The bundled copy is the fallback (first launch, offline, or a bad download).
    static func downloadedURL(_ id: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("feed/maps/\(id).json")
    }

    static func load(_ id: String) -> RiverMap? {
        if let m = cache[id] { return m }
        if let data = try? Data(contentsOf: downloadedURL(id)), let m = decodeChecked(data, id: id) {
            cache[id] = m
            return m
        }
        let url = Bundle.main.url(forResource: id, withExtension: "json", subdirectory: "Rivers")
            ?? Bundle.main.url(forResource: id, withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(RiverMap.self, from: data) else { return nil }
        cache[id] = m
        return m
    }

    /// A downloaded map is used only if it decodes, is for this river and still has its river line and points,
    /// so a broken server file can never blank the map.
    static func decodeChecked(_ data: Data, id: String) -> RiverMap? {
        guard let m = try? JSONDecoder().decode(RiverMap.self, from: data),
              m.id == id, m.riverLine.count > 10, !m.points.isEmpty else { return nil }
        return m
    }

    /// Saves a newer server copy and drops the in-memory one so the next screen shows it.
    static func storeDownloaded(_ data: Data, id: String) {
        guard FeedWhole.check("maps/\(id).json", data), decodeChecked(data, id: id) != nil else { return }
        let dest = downloadedURL(id)
        if (try? Data(contentsOf: dest)) == data { return }
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: dest, options: .atomic)
        cache[id] = nil
    }
}

struct MapGauge: Codable, Hashable, Identifiable {
    var id: String { usgs }
    let usgs: String
    let name: String
    let params: [String]?
    let note: String?
}

struct MapReach: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let dam: String?
    let generationPhone: String?
    enum CodingKeys: String, CodingKey { case id, name, dam, generationPhone = "generation_phone" }
}

struct WeatherAnchor: Codable, Hashable {
    let name: String?
    let lat: Double
    let lon: Double
    let radar: String?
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
        case "dock": "Trout dock"
        case "lodge": "Lodging"
        default: "Landmark"
        }
    }

    var symbol: String {
        switch type {
        case "ramp": "sailboat.fill"
        case "walkin": "figure.walk"
        case "shoal": "water.waves"
        case "youth": "figure.and.child.holdinghands"
        case "dock": "ferry.fill"
        case "lodge": "bed.double.fill"
        default: "mappin"
        }
    }

    /// Marker shape by type, so ramps and walk-ins differ by more than color:
    /// ramp = rounded square, shoal = diamond, youth = star, others = circle.
    static func markerPath(_ type: String, in r: CGRect) -> Path {
        switch type {
        case "ramp":
            return Path(roundedRect: r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06), cornerRadius: r.width * 0.18)
        case "shoal":
            var p = Path()
            p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY)); p.closeSubpath()
            return p
        case "youth":
            var p = Path()
            let R = r.width * 0.62, rr = R * 0.45
            for i in 0..<10 {
                let a = Double(i) * .pi / 5 - .pi / 2
                let rad = i.isMultiple(of: 2) ? R : rr
                let pt = CGPoint(x: r.midX + rad * cos(a), y: r.midY + rad * sin(a))
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
            return p
        case "dock", "lodge":
            // Dock: a little house (pentagon); lodge: hexagon.
            let n = type == "dock" ? 5 : 6
            var p = Path()
            let R = r.width * 0.58
            for i in 0..<n {
                let a = Double(i) * 2 * .pi / Double(n) - .pi / 2
                let pt = CGPoint(x: r.midX + R * cos(a), y: r.midY + R * sin(a))
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
            return p
        default:
            return Path(ellipseIn: r)
        }
    }

    var color: Color {
        switch type {
        case "ramp": RiverPalette.ramp
        case "walkin": RiverPalette.walkin
        case "shoal": RiverPalette.shoal
        case "youth": RiverPalette.youth
        case "dock", "lodge": RiverPalette.dock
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
    /// Trout docks and lodges: warm sand, clear of the C&R red and the ramp/walk-in colours.
    static let dock = Color(red: 0.88, green: 0.76, blue: 0.54)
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
    static let pin = Color(red: 0.72, green: 0.45, blue: 0.98)
    static let you = Color(red: 0.20, green: 0.52, blue: 1.0)
    /// Map card background; also the halo behind map labels.
    static let mapBackground = Color(red: 0.05, green: 0.07, blue: 0.10)

    /// Generation status. None of them is green: no status means the river is safe to enter.
    static let statusOff = Color(red: 0.73, green: 0.80, blue: 0.88)      // a plain grey-blue
    static let statusLow = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let unknown = Color(red: 0.87, green: 0.90, blue: 0.93)
    /// An hour without a reading. Solid, so it still shows when drawn over an orange scheduled bar.
    static let missing = Color(red: 0.38, green: 0.43, blue: 0.47)
    /// Text for a warning or something we don't know.
    static let warnInk = Color(red: 1.0, green: 0.89, blue: 0.63)
    static let statusSoon = Color(red: 0.98, green: 0.74, blue: 0.25)
    static let statusOn = Color(red: 0.95, green: 0.36, blue: 0.36)

    /// Blue-grey to orange for a probability, grey when unknown. Never green: low odds don't make a river safe.
    static func risk(_ p: Double?) -> Color {
        guard let p else { return unknown.opacity(0.4) }
        let x = min(max(p, 0), 1)
        return Color(red: (125 + 120 * x) / 255, green: (150 - 10 * x) / 255, blue: (180 - 129 * x) / 255)
    }
}

extension GenStatus {
    var color: Color {
        switch self {
        case .on, .release: RiverPalette.statusOn
        case .low: RiverPalette.statusLow
        case .due, .soon: RiverPalette.statusSoon
        case .off: RiverPalette.statusOff
        case .delayed, .unknown: RiverPalette.unknown
        }
    }
    var symbol: String {
        switch self {
        case .on, .low: "bolt.fill"
        case .release: "water.waves"
        case .due, .soon: "clock.fill"
        case .off: "gauge.with.dots.needle.0percent"
        case .delayed, .unknown: "exclamationmark.triangle.fill"
        }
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
            for ring in map.lakeOutline ?? map.lake {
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
    /// The user's own position (lon, lat), drawn as a blue dot.
    var you: [Double]? = nil
    /// The user's saved spots (lon, lat).
    var pins: [[Double]] = []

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
            // Markers first, then labels in priority order. Each label tries right, left,
            // above and below its marker and is skipped if all four would cover the river,
            // a marker or another label (zoom in or tap a marker to see it).
            var taken: [CGRect] = []
            var line: [CGRect] = []
            let lw = w * 0.9
            let creekPts = (map.creeks ?? [:]).values.flatMap { $0 }
            for c in (map.riverLine + map.areas.flatMap(\.line) + creekPts).map(proj.point) {
                line.append(CGRect(x: c.x - lw, y: c.y - lw, width: lw * 2, height: lw * 2))
            }
            taken.append(damRect)
            for p in map.points {
                let c = proj.point(p.coord)
                let r = (p == selected ? dm * 1.0 : dm * 0.62)
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                taken.append(rect)
                let shape = MapPoint.markerPath(p.type, in: rect)
                ctx.fill(shape, with: .color(p.color))
                ctx.stroke(shape, with: .color(.black.opacity(0.7)), lineWidth: 1)
            }
            guard labels else { return }
            func label(_ text: Text, at c: CGPoint, gap: CGFloat, force: Bool = false) {
                let r = ctx.resolve(text)
                let sz = r.measure(in: CGSize(width: 400, height: 60))
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
                let h = sz.height, wd = sz.width
                func spots(_ gap: CGFloat) -> [CGRect] { [
                    CGRect(x: c.x + gap, y: c.y - h / 2, width: wd, height: h),             // right
                    CGRect(x: c.x - gap - wd, y: c.y - h / 2, width: wd, height: h),        // left
                    CGRect(x: c.x + gap * 0.6, y: c.y - gap * 0.6 - h, width: wd, height: h), // upper right
                    CGRect(x: c.x + gap * 0.6, y: c.y + gap * 0.6, width: wd, height: h),     // lower right
                    CGRect(x: c.x - gap * 0.6 - wd, y: c.y - gap * 0.6 - h, width: wd, height: h),
                    CGRect(x: c.x - gap * 0.6 - wd, y: c.y + gap * 0.6, width: wd, height: h),
                    CGRect(x: c.x - wd / 2, y: c.y - gap - h, width: wd, height: h),        // above
                    CGRect(x: c.x - wd / 2, y: c.y + gap, width: wd, height: h),            // below
                ] }
                let candidates = spots(gap)
                // The text's middle band must clear the river; its edges may touch it.
                func free(_ rect: CGRect) -> Bool {
                    let core = rect.insetBy(dx: 2, dy: h * 0.28)
                    return bounds.contains(rect)
                        && !taken.contains(where: { $0.insetBy(dx: -2, dy: -1).intersects(rect) })
                        && !line.contains(where: { $0.intersects(core) })
                }
                // A label that must show (dam, selection) takes the spot that covers the least.
                func cost(_ rect: CGRect) -> Int {
                    let core = rect.insetBy(dx: 2, dy: h * 0.28)
                    return line.filter { $0.intersects(core) }.count
                        + 50 * taken.filter { $0.intersects(rect) }.count
                        + (bounds.contains(rect) ? 0 : 1000)
                }
                // Labels that must show may also step further out to get clear of the river.
                let far = force ? spots(gap + 10) + spots(gap + 22) : []
                guard let rect = candidates.first(where: free) ?? far.first(where: free)
                        ?? (force ? (candidates + far).min { cost($0) < cost($1) } : nil)
                else { return }
                taken.append(rect)
                // Dark halo in the map's background color so a line never cuts through the letters.
                var halo = ctx
                halo.addFilter(.shadow(color: RiverPalette.mapBackground, radius: 1.2))
                halo.addFilter(.shadow(color: RiverPalette.mapBackground, radius: 2.2))
                halo.draw(r, in: rect)
                ctx.draw(r, in: rect)
            }
            label(Text(map.damTitle).font(labelFont.bold()).foregroundStyle(RiverPalette.dam),
                  at: d, gap: dm + 4, force: true)
            if let sel = selected {
                label(Text(sel.name).font(labelFont.bold()).foregroundStyle(.white), at: proj.point(sel.coord), gap: dm + 4, force: true)
            }
            let order = map.points.filter { $0 != selected && $0.type != "landmark" }
                .sorted { ($0.type == "ramp" ? 0 : $0.type == "youth" ? 1 : 2, $0.mile) < ($1.type == "ramp" ? 0 : $1.type == "youth" ? 1 : 2, $1.mile) }
            for p in order {
                label(Text(p.name).font(labelFont).foregroundStyle(.white), at: proj.point(p.coord), gap: dm * 0.62 + 4)
            }
            // Named places (islands, holes, fords) last, dimmer and in italics: they only appear
            // where they fit, so more show up as the user zooms in.
            for p in map.points where p != selected && p.type == "landmark" {
                label(Text(p.name).font(labelFont.italic()).foregroundStyle(.white.opacity(0.72)),
                      at: proj.point(p.coord), gap: dm * 0.5 + 3)
            }
            // Saved spots: violet pins.
            for c in pins {
                let q = proj.point(c)
                let r = dm * 0.85
                let head = CGRect(x: q.x - r, y: q.y - r * 2.6, width: r * 2, height: r * 2)
                var stem = Path()
                stem.move(to: CGPoint(x: q.x, y: q.y)); stem.addLine(to: CGPoint(x: q.x, y: head.maxY))
                ctx.stroke(stem, with: .color(.white), lineWidth: 1.5)
                ctx.fill(Path(ellipseIn: head), with: .color(RiverPalette.pin))
                ctx.stroke(Path(ellipseIn: head), with: .color(.white), lineWidth: 1.2)
            }
            // The user's position.
            if let you {
                let q = proj.point(you)
                let r = dm * 0.8
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - r * 2.4, y: q.y - r * 2.4, width: r * 4.8, height: r * 4.8)),
                         with: .color(RiverPalette.you.opacity(0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - r - 1.5, y: q.y - r - 1.5, width: r * 2 + 3, height: r * 2 + 3)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(RiverPalette.you))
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
    /// When given, only the kinds this map actually has are listed.
    var map: RiverMap? = nil

    var body: some View {
        let all: [(String, Color, String)] = [
            ("Catch & release", RiverPalette.catchRelease, "line.diagonal"),
            ("Seasonal C&R", RiverPalette.seasonal, "line.diagonal"),
            ("Special regs", RiverPalette.special, "line.diagonal"),
            ("Boat ramp", RiverPalette.ramp, "square.fill"),
            ("Walk-in", RiverPalette.walkin, "circle.fill"),
            ("Shoal", RiverPalette.shoal, "diamond.fill"),
            ("Youth area", RiverPalette.youth, "star.fill"),
            ("Trout dock", RiverPalette.dock, "pentagon.fill"),
            ("Lodging", RiverPalette.dock, "hexagon.fill"),
        ]
        let kinds: [String: String] = ["Catch & release": "a:cr", "Seasonal C&R": "a:seasonal", "Special regs": "a:special",
                                       "Boat ramp": "ramp", "Walk-in": "walkin", "Shoal": "shoal", "Youth area": "youth",
                                       "Trout dock": "dock", "Lodging": "lodge"]
        let present: Set<String>? = map.map { m in
            Set(m.points.map(\.type) + m.areas.map { "a:" + ($0.kind == "closed" ? "cr" : $0.kind) })
        }
        let items = present.map { p in all.filter { p.contains(kinds[$0.0] ?? "") } } ?? all
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.0) { item in
                Label { Text(item.0) } icon: { Image(systemName: item.2).foregroundStyle(item.1) }
                    .font(.caption)
            }
        }
    }
}
