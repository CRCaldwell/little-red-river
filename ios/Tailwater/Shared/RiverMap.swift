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
    private static var charts: [String: RiverChart.Scene] = [:]

    /// Where FeedStore saves the server's copy (maps/<id>.json), so access points, docks and notes can change
    /// without an app update. The bundled copy is the fallback (first launch, offline, or a bad download).
    static func downloadedURL(_ id: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("feed/maps/\(id).json")
    }

    static func load(_ id: String) -> RiverMap? {
        if let m = cache[id] { return m }
        let m = read(id)?.map
        cache[id] = m
        return m
    }

    /// The same map with its setting (creeks, roads, towns, the river at its true width), which ships with the app: ready to draw.
    static func chart(_ id: String) -> RiverChart.Scene? {
        if let s = charts[id] { return s }
        guard let data = read(id)?.data else { return nil }
        let s = chart(data, setting: resource("ground_\(id)", in: "Ground").flatMap { try? Data(contentsOf: $0) }, id: id)
        charts[id] = s
        return s
    }
    static func chart(_ map: Data, setting: Data?, id: String) -> RiverChart.Scene? {
        func object(_ d: Data?) -> RiverChart.Object? { d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? RiverChart.Object } }
        guard let m = object(map) else { return nil }
        return RiverChart.Scene(m, setting: object(setting).flatMap { $0["id"] as? String == id ? $0 : nil })
    }

    private static func read(_ id: String) -> (map: RiverMap, data: Data)? {
        if let data = try? Data(contentsOf: downloadedURL(id)), FeedWhole.complete("maps/\(id).json", data), let m = decodeChecked(data, id: id) { return (m, data) }
        guard let url = resource(id, in: "Rivers"), let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(RiverMap.self, from: data) else { return nil }
        return (m, data)
    }
    private static func resource(_ name: String, in folder: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "json", subdirectory: folder) ?? Bundle.main.url(forResource: name, withExtension: "json")
    }

    /// A downloaded map is used only if it is complete (FeedWhole), decodes, is for this river and still has its river line and points,
    /// so a broken server file can never blank the map.
    static func decodeChecked(_ data: Data, id: String) -> RiverMap? {
        guard let m = try? JSONDecoder().decode(RiverMap.self, from: data),
              m.id == id, m.riverLine.count > 10, !m.points.isEmpty else { return nil }
        return m
    }

    /// Saves a newer server copy and drops the in-memory one so the next screen shows it.
    static func storeDownloaded(_ data: Data, id: String) {
        guard decodeChecked(data, id: id) != nil else { return }
        if FeedWhole.save("maps/\(id).json", data, to: downloadedURL(id)) == data { cache[id] = nil; charts[id] = nil }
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

    var latitude: Double { coord[1] }
    var longitude: Double { coord[0] }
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
}

/// One colour system for the river outlines and status, shared by every app. The river map's own colours are in RiverMapArt.
enum RiverPalette {
    static let dock = Color(red: 0.88, green: 0.76, blue: 0.54)
    static let lake = Color(red: 0.16, green: 0.42, blue: 0.62)
    static let lakeEdge = Color(red: 0.45, green: 0.74, blue: 0.93)
    static let river = Color(red: 0.49, green: 0.78, blue: 0.96)
    static let seasonal = Color(red: 0.98, green: 0.62, blue: 0.30)
    static let walkin = Color(red: 0.75, green: 0.90, blue: 1.0)
    static let youth = Color(red: 1.0, green: 0.84, blue: 0.30)
    static let dam = Color(red: 0.98, green: 0.62, blue: 0.20)
    static let pin = Color(red: 0.72, green: 0.45, blue: 0.98)
    static let you = Color(red: 0.20, green: 0.52, blue: 1.0)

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
        case .due, .ran, .soon: RiverPalette.statusSoon
        case .off: RiverPalette.statusOff
        case .delayed, .unknown: RiverPalette.unknown
        }
    }
    var symbol: String {
        switch self {
        case .on, .low: "bolt.fill"
        case .release: "water.waves"
        case .due, .ran, .soon: "clock.fill"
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
