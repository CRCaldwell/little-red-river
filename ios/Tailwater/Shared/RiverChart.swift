import Foundation

/// The river map: what to draw, and where each name fits. The same rules as the web app's docs/app/js/rivermap.js and Android's
/// RiverChart.kt, in the same order, so every version shows the same map (RiverChartTests compares them). Change all three together.
///
///  1. Symbols and names keep their size while you zoom; only the ground under them grows. Zooming in makes room.
///  2. Everything is placed in order of importance. Whatever would touch something already placed waits until you zoom in.
enum RiverChart {
    static let mile = 1609.344
    private static let close = 350.0
    private static let ky = 110_540.0

    typealias Object = [String: Any]

    struct P: Hashable { var x: Double; var y: Double }
    struct Box { var x0, y0, x1, y1: Double }
    /// What the screen shows: its middle in metres, and screen points per metre.
    struct Eye: Hashable { var x: Double; var y: Double; var s: Double }

    /// Smallest map scale (points per mile) at which a kind of place appears, its order of importance, and its radius.
    static let kinds: [String: (from: Double, rank: Int, r: Double)] = [
        "ramp": (0, 1, 11), "youth": (0, 2, 11), "walkin": (11, 3, 11), "dock": (22, 4, 10),
        "lodge": (22, 5, 10), "shoal": (22, 6, 6), "landmark": (45, 7, 4), "dam": (0, 0, 10),
    ]

    enum Typeface: String, CaseIterable {
        case place, minor, dam, town, creek, river, lake, area, shield
        var size: Double {
            switch self {
            case .place: return 13
            case .minor, .area: return 12
            case .dam, .town: return 14
            case .creek: return 12.5
            case .river, .lake: return 15
            case .shield: return 10.5
            }
        }
    }

    struct Place {
        let i: Int
        let name: String, type: String
        let mile: Double?
        let coord: [Double]?          // lon, lat
        let note: String?, source: String?, regSection: String?
        let approx: Bool, fromMile: Bool
        let at: P?
        var isMouth: Bool { type == "landmark" && name.hasSuffix(" mouth") }
        /// The other dams along a river (Carpenter, Remmel) are landmarks in the feed; the map gives them the dam symbol.
        var shown: String { type == "landmark" && name.hasSuffix(" Dam") ? "dam" : type }
        /// Is this place's coordinate our own reading off the river line, rather than a published one?
        var estimated: Bool { approx || fromMile }
    }
    struct Season: Equatable { let from: String, to: String }
    struct Area {
        let i: Int
        let name: String, kind: String
        let fromMile: Double, toMile: Double
        /// False when the feed doesn't say where the area ends.
        let measured: Bool
        let note: String?, regSection: String?
        let season: Season?
        /// The feed gives dates for this rule, but they can't be read.
        let undated: Bool
        let pts: [P]
    }
    struct Creek { let name: String; let mile: Double?, miles: Double?; let side: String?; let pts: [P]; let point: Place? }
    struct Lake { let name: String; let rings: [[P]]; let label: [(at: P, room: Double)] }
    struct Road { let no: String, kind: String; let lines: [[P]] }
    struct Town { let name: String; let off: Double; let at: P }
    struct Section: Hashable { let name: String; let from: Double, to: Double }

    final class Scene {
        let lon0: Double, lat0: Double, kx: Double
        let riverName: String, damLabel: String, riverMiles: Double?
        let river: [P], banks: [[[P]]], wide: [[P]], width: Double
        let lakes: [Lake], creeks: [Creek], roads: [Road], lanes: [[P]], towns: [Town], areas: [Area]
        let dam: P?, places: [Place], points: [Place], sections: [Section], source: String?
        /// Mouths with no creek line to tap still get a dot.
        let orphanMouths: Set<Int>

        /// `m` = the feed's map (places, regulation areas), `g` = the bundled setting (ground_<id>.json). Works without `g`, only plainer.
        init?(_ m: Object, setting g: Object?) {
            let box = [m["mapBbox"], m["bbox"]].map { numbers($0) }.first { $0.count >= 4 }
            guard let b = box else { return nil }
            let lon0 = (b[0] + b[2]) / 2, lat0 = (b[1] + b[3]) / 2, kx = 111_320 * cos(lat0 * .pi / 180)
            func w(_ c: [Double]) -> P { P(x: (c[0] - lon0) * kx, y: (lat0 - c[1]) * ky) }
            func raw(_ v: Any?) -> [P] { array(v).compactMap { pair($0).map(w) } }
            // Lines are stored as steps of 1/100,000 degree, longitude and latitude in turn.
            func line(_ v: Any?) -> [P] {
                let a = array(v); var x = 0.0, y = 0.0, out: [P] = []
                out.reserveCapacity(a.count / 2)
                for i in stride(from: 0, to: a.count - 1, by: 2) { x += number(a[i]) ?? 0; y += number(a[i + 1]) ?? 0; out.append(w([x / 1e5, y / 1e5])) }
                return out
            }
            let river = g != nil ? line(g?["river"]) : raw(m["riverLine"])
            let main = text(m["damLabel"]) ?? "\(text(m["name"]) ?? "") Dam"
            let places = objects(m["points"]).enumerated().map { i, p in
                Place(i: i, name: text(p["name"]) ?? "", type: text(p["type"]) ?? "landmark", mile: number(p["mile"]), coord: pair(p["coord"]),
                      note: text(p["note"]), source: text(p["source"]), regSection: text(p["reg_section"]),
                      approx: p["approx"] as? Bool ?? false, fromMile: p["fromMile"] as? Bool ?? false, at: pair(p["coord"]).map(w))
            }
            // A creek with rules of its own (Dry Run Creek) is listed as the place to fish, and a tap on its line opens that entry.
            func mouth(_ name: String) -> Place? { places.first { $0.name == "\(name) mouth" } ?? places.first { $0.type == "youth" && $0.name.hasPrefix(name) } }
            let creeks: [Creek]
            if let g {
                creeks = objects(g["creeks"]).map { c in
                    let n = text(c["name"]) ?? ""
                    return Creek(name: n, mile: number(c["mile"]), miles: number(c["miles"]), side: text(c["side"]), pts: line(c["line"]), point: mouth(n))
                }
            } else {
                creeks = (m["creeks"] as? Object ?? [:]).sorted { $0.key < $1.key }.map { Creek(name: $0.key, mile: nil, miles: nil, side: nil, pts: raw($0.value), point: mouth($0.key)) }
            }
            let shown = creeks.filter { !$0.pts.isEmpty }
            let points = places.filter { $0.at != nil && !($0.shown == "dam" && $0.name == main) }
            (self.lon0, self.lat0, self.kx) = (lon0, lat0, kx)
            riverName = text(m["river"]) ?? "River"; damLabel = main; riverMiles = number(m["riverMiles"])
            self.river = river; self.places = places; self.creeks = shown; self.points = points
            banks = array(g?["banks"]).map { array($0).map(line) }
            wide = array(g?["wide"]).map(line)
            width = number(g?["width"]) ?? 60
            lakes = g != nil
                ? objects(g?["lakes"]).map { l in
                    Lake(name: text(l["name"]) ?? "", rings: array(l["rings"]).map(line),
                         label: array(l["label"]).compactMap { s in pair(s).map { (w($0), number(array(s).dropFirst(2).first) ?? 0) } })
                }
                : array(m["lake"]).map { Lake(name: "", rings: [raw($0)], label: []) }
            roads = objects(g?["roads"]).map { Road(no: text($0["no"]) ?? "", kind: text($0["kind"]) ?? "", lines: array($0["lines"]).map(line)) }
            lanes = array(g?["lanes"]).map(line)
            towns = objects(g?["towns"]).compactMap { t in pair(t["at"]).map { Town(name: text(t["name"]) ?? "", off: number(t["off"]) ?? 0, at: w($0)) } }
            areas = (objects(m["closures"]).map { ($0, true) } + objects(m["areas"]).map { ($0, false) }).enumerated().map { i, e in
                let (a, shut) = e, name = text(a["name"]) ?? "", season = Season(a["season"])
                return Area(i: i, name: name.isEmpty ? (shut ? "Closed water" : "Special rules") : name, kind: shut ? "closed" : text(a["kind"]) ?? "cr",
                            fromMile: number(a["fromMile"]) ?? 0, toMile: number(a["toMile"]) ?? 0, measured: a["toMile"] != nil,
                            note: text(a["note"]), regSection: text(a["reg_section"]), season: season, undated: season == nil && a["season"] != nil,
                            pts: along(river, raw(a["line"])))
            }
            dam = pair(m["dam"]).map(w)
            sections = objects(g?["sections"]).map { Section(name: text($0["name"]) ?? "", from: number($0["from"]) ?? 0, to: number($0["to"]) ?? 0) }
            source = text(g?["source"])
            orphanMouths = Set(points.filter { q in q.isMouth && !shown.contains { $0.point?.i == q.i } }.map(\.i))
        }

        func w(_ lon: Double, _ lat: Double) -> P { P(x: (lon - lon0) * kx, y: (lat0 - lat) * ky) }
        func lonLat(_ p: P) -> [Double] { [lon0 + p.x / kx, lat0 - p.y / ky] }
    }

    // ---------- reading the files ----------
    // Anything unreadable is skipped rather than refusing the map: a closure must survive a damaged entry beside it.
    private static func array(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
    private static func objects(_ v: Any?) -> [Object] { array(v).compactMap { $0 as? Object } }
    private static func text(_ v: Any?) -> String? { v as? String }
    private static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private static func numbers(_ v: Any?) -> [Double] { array(v).compactMap(number) }
    private static func pair(_ v: Any?) -> [Double]? {
        let a = array(v)
        guard a.count >= 2, let x = number(a[0]), let y = number(a[1]) else { return nil }
        return [x, y]
    }

    // ---------- lines ----------
    private struct Near { var d: Double, i: Int, t: Double }
    private static func nearest(on line: [P], to p: P) -> Near {
        var best = Near(d: .infinity, i: 0, t: 0)
        guard line.count > 1 else { return best }
        for i in 0..<(line.count - 1) {
            let a = line[i], dx = line[i + 1].x - a.x, dy = line[i + 1].y - a.y, l2 = dx * dx + dy * dy
            let t = l2 != 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2, 0), 1) : 0
            let d = hypot(a.x + t * dx - p.x, a.y + t * dy - p.y)
            if d < best.d { best = Near(d: d, i: i, t: t) }
        }
        return best
    }
    private static func point(_ l: [P], _ n: Near) -> P { P(x: l[n.i].x + (l[n.i + 1].x - l[n.i].x) * n.t, y: l[n.i].y + (l[n.i + 1].y - l[n.i].y) * n.t) }

    /// The stretch of the detailed river between the two ends the feed gives for a regulation area.
    private static func along(_ river: [P], _ part: [P]) -> [P] {
        guard river.count > 1, part.count > 1 else { return part }
        var a = nearest(on: river, to: part[0]), b = nearest(on: river, to: part[part.count - 1])
        if a.d > 400 || b.d > 400 { return part }   // not on this river: draw exactly what the feed says
        if a.i > b.i || (a.i == b.i && a.t > b.t) { swap(&a, &b) }
        return [point(river, a)] + (a.i < b.i ? Array(river[(a.i + 1)...b.i]) : []) + [point(river, b)]
    }

    /// River line between two river miles (for the "Dam to Cotter" buttons), measured the way the feed counts miles.
    static func stretch(_ scene: Scene, from: Double, to: Double) -> [P] {
        let l = scene.river
        guard l.count > 1 else { return l }
        var cum = [0.0]
        for i in 1..<l.count { cum.append(cum[i - 1] + hypot(l[i].x - l[i - 1].x, l[i].y - l[i - 1].y)) }
        let k = (scene.riverMiles ?? cum[cum.count - 1] / mile) / cum[cum.count - 1]
        return l.indices.filter { cum[$0] * k >= from - 0.05 && cum[$0] * k <= to + 0.05 }.map { l[$0] }
    }

    /// The room the map's buttons take in its upper right corner.
    static let buttonsW = 58.0, buttonsH = 292.0
    /// The room the "Save a spot" button takes: it starts 38 points from the left edge, or beside a card.
    static let saveW = 176.0, saveH = 54.0

    /// `corners` also keeps the line out from under the "Save a spot" button (upper left) and off the scale (lower left).
    static func fit(_ pts: [P], _ w: Double, _ h: Double, pad: Double = 46, buttons: Bool = true, corners: Bool = false) -> Eye {
        guard let f = pts.first else { return Eye(x: 0, y: 0, s: 0.01) }
        var x0 = f.x, x1 = f.x, y0 = f.y, y1 = f.y
        for p in pts { x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
        let px = min(pad, w * 0.14), py = min(pad, h * 0.14)
        /// Drawn clear of `r` points at the right, `t` at the top and `b` at the bottom.
        func eye(_ r: Double, _ t: Double = 0, _ b: Double = 0) -> Eye {
            let s = min((w - r - 2 * px) / max(x1 - x0, 400), (h - t - b - 2 * py) / max(y1 - y0, 400))
            return Eye(x: (x0 + x1) / 2 + r / 2 / s, y: (y0 + y1) / 2 - (t - b) / 2 / s, s: s)
        }
        /// Whether part of the line lies in a corner of the screen.
        func under(_ v: Eye, _ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> Bool {
            pts.contains { x.contains(($0.x - v.x) * v.s + w / 2) && y.contains(($0.y - v.y) * v.s + h / 2) }
        }
        // The map's buttons stand down the right side. When they would cover part of it (Norfork Dam), it is drawn beside them instead.
        if corners {
            let r = buttonsW - px / 2, t = max(0, saveH + 14 - py), b = max(0, 58 - py)
            let views = [(0, 0, 0), (0, t, 0), (0, 0, b), (0, t, b), (r, 0, 0), (r, t, 0), (r, 0, b), (r, t, b)].map { eye($0.0, $0.1, $0.2) }
            let clear = views.filter { !under($0, (w - buttonsW - 12)...w, 0...buttonsH) && !under($0, 0...(38 + saveW + 12), 0...(saveH + 12)) && !under($0, 0...160, (h - 52)...h) }
            return clear.max { $0.s < $1.s } ?? views[7]
        }
        let v = eye(0)
        return buttons && pts.contains { ($0.x - v.x) * v.s + w / 2 > w - buttonsW - 12 && ($0.y - v.y) * v.s + h / 2 < buttonsH } ? eye(buttonsW - px / 2) : v
    }

    // ---------- seasons ----------
    static let central = TimeZone(identifier: "America/Chicago")!
    private static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = central; return c }()
    /// Today as "MM-DD" on the river, in Central time, wherever the reader is.
    static func riverDay(_ now: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: now)
        return String(format: "%02d-%02d", c.month ?? 1, c.day ?? 1)
    }
    /// Seconds until the date changes on the river. Never more than an hour, so a clock change in between can't make it late.
    static func untilMidnight(_ now: Date) -> Double {
        let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        return min(max(calendar.startOfDay(for: next).timeIntervalSince(now), 0.001), 3600)
    }
    /// Is this rule in force on that day? Both dates count, and a season may run past New Year. No season = all year.
    static func inSeason(_ s: Season?, _ day: String) -> Bool {
        guard let s else { return true }
        return s.from <= s.to ? day >= s.from && day <= s.to : day >= s.from || day <= s.to
    }
    /// Water closed for a season, today: it is announced above the map, since from far out its band is only a speck.
    static func closedNow(_ scene: Scene, _ day: String) -> [Area] { scene.areas.filter { $0.kind == "closed" && ($0.undated || ($0.season != nil && inSeason($0.season, day))) } }
    /// Areas that share water with this one in another season.
    static func otherSeasons(_ scene: Scene, _ a: Area) -> [Area] {
        scene.areas.filter { o in o.i != a.i && o.season != nil && a.season != nil && o.fromMile < a.toMile - 0.05 && o.toMile > a.fromMile + 0.05 }
    }
    /// Areas in force that day that begin where this one ends, or overlap it: a tap near the line between them must lead to both.
    static func nextTo(_ scene: Scene, _ a: Area, _ day: String) -> [Area] {
        let other = Set(otherSeasons(scene, a).map(\.i))
        return scene.areas.filter { o in o.i != a.i && o.measured && a.measured && inSeason(o.season, day) && !other.contains(o.i) && o.fromMile <= a.toMile + 0.05 && o.toMile >= a.fromMile - 0.05 }
    }
    /// The bands to draw that day: where two seasons share the water, only the one in force.
    static func areasOn(_ scene: Scene, _ day: String) -> [Area] {
        scene.areas.filter { a in inSeason(a.season, day) || !otherSeasons(scene, a).contains { inSeason($0.season, day) } }
    }
    /// "35.51110, -91.99590", the way phones, GPS units and map searches take it.
    static func gps(_ c: [Double]) -> String { String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), c[1], c[0]) }

    // ---------- placing symbols and names ----------
    private static func hits(_ a: Box, _ b: Box) -> Bool { a.x0 < b.x1 && a.x1 > b.x0 && a.y0 < b.y1 && a.y1 > b.y0 }
    private static func around(_ x: Double, _ y: Double, _ r: Double) -> Box { Box(x0: x - r, y0: y - r, x1: x + r, y1: y + r) }
    private static let dates = try! NSRegularExpression(pattern: #"^(.*\S)\s*(\((?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) .*\))$"#)

    /// Two balanced lines for a long name, as on a printed map. Dates in a regulation area's name always show, on their
    /// own line: the same water can be open, catch-and-release or closed.
    static func wrap(_ name: String, _ most: Int = 17) -> [String] {
        let s = name as NSString
        if let d = dates.firstMatch(in: name, range: NSRange(location: 0, length: s.length)) { return wrap(s.substring(with: d.range(at: 1)), most) + [s.substring(with: d.range(at: 2))] }
        if s.length <= most { return [name] }
        var worst = Int.max, at = -1
        for i in 1..<s.length where s.character(at: i) == 32 { let w = max(i, s.length - i - 1); if w < worst { worst = w; at = i } }
        return at < 0 ? [name] : [s.substring(to: at), s.substring(from: at + 1)]
    }

    /// Evenly spaced screen points along a line, only where it is on (or just off) the screen.
    private static func sample(_ pts: [P], _ v: Eye, _ w: Double, _ h: Double, _ step: Double) -> [P] {
        var out: [P] = [], prev: P?, carry = 0.0
        for p in pts {
            let q = P(x: (p.x - v.x) * v.s + w / 2, y: (p.y - v.y) * v.s + h / 2)
            if let o = prev {
                let len = hypot(q.x - o.x, q.y - o.y)
                if max(o.x, q.x) < -20 || min(o.x, q.x) > w + 20 || max(o.y, q.y) < -20 || min(o.y, q.y) > h + 20 { carry = 0 } else {
                    var d = step - carry
                    while d <= len { out.append(P(x: o.x + ((q.x - o.x) * d) / len, y: o.y + ((q.y - o.y) * d) / len)); d += step }
                    carry = len - (d - step)
                }
            }
            prev = q
        }
        return out
    }

    struct Marker { let kind: String; let x, y, r: Double; let place: Place?; let selected: Bool }
    enum Anchor: String { case start, middle, end }
    /// `box` for a level name (x is its left, right or middle by `anchor`); `angle` in radians for one written along the water.
    struct Label {
        var lines: [String], face: Typeface, x: Double, y: Double
        var anchor = Anchor.middle, lineHeight = 0.0
        var leader: (from: P, to: P)?
        var box: Box?
        var angle: Double?
        var tag: Tag
    }
    struct Tag { var place: Place?; var creek: String?; var area: Area?; var selected = false }
    struct Shield { let x, y, w: Double; let no: String; let us: Bool }
    struct TownDot { let x, y: Double; let name: String }
    /// What the person chose. An area goes by its place in the list, because two can have the same name.
    enum Choice: Hashable { case place(String), creek(String), area(Int) }
    struct Layout {
        var markers: [Marker] = [], labels: [Label] = [], shields: [Shield] = [], towns: [TownDot] = []
        var hidden = 0, ppm = 0.0, half = 0.0
        var areas: [Area] = []
    }

    /// Decide what shows at this view, in points. `measure` gives a text's width; `keepClear` holds boxes used by buttons.
    static func layout(_ scene: Scene, _ view: Eye, _ w: Double, _ h: Double, chosen choice: Choice? = nil, keepClear: [Box] = [], day: String, measure: (String, Typeface) -> Double) -> Layout {
        func sx(_ p: P) -> Double { (p.x - view.x) * view.s + w / 2 }
        func sy(_ p: P) -> Double { (p.y - view.y) * view.s + h / 2 }
        func on(_ x: Double, _ y: Double, _ m: Double = 0) -> Bool { x > -m && x < w + m && y > -m && y < h + m }
        var selectedPlace: String?, selectedCreek: String?
        if case .place(let n)? = choice { selectedPlace = n }
        if case .creek(let n)? = choice { selectedCreek = n }
        var out = Layout(), taken = keepClear
        let ppm = view.s * mile, areas = areasOn(scene, day)
        let small = ppm < 11 ? 0.65 : ppm < 20 ? 0.8 : 1
        let far = ppm >= 11   // on a phone showing 90 miles, only the names that sit right beside their symbol
        let half = max(2.5, scene.width * view.s / 2)
        (out.ppm, out.half, out.areas) = (ppm, half, areas)

        // 1. Symbols. The dam first, then by kind; one that would sit on a more important one waits for a closer look.
        if let d = scene.dam, on(sx(d), sy(d), 10) {
            out.markers.append(Marker(kind: "dam", x: sx(d), y: sy(d), r: 10, place: nil, selected: false)); taken.append(around(sx(d), sy(d), 10))
        }
        let landmark = kinds["landmark"]!
        let order = scene.points.filter { !$0.isMouth || scene.orphanMouths.contains($0.i) }
            .map { (p: $0, k: kinds[$0.shown] ?? landmark, sel: $0.name == selectedPlace) }
            .sorted { a, b in
                if a.sel != b.sel { return a.sel }
                if a.k.rank != b.k.rank { return a.k.rank < b.k.rank }
                let am = a.p.mile ?? 0, bm = b.p.mile ?? 0
                return am != bm ? am < bm : a.p.i < b.p.i
            }
        for q in order {
            guard let at = q.p.at else { continue }
            var x = sx(at), y = sy(at)
            if !on(x, y, 4) { continue }
            let r = q.sel ? 20 : q.k.r * small
            func clash(_ px: Double, _ py: Double) -> Bool { out.markers.contains { hypot($0.x - px, $0.y - py) < ($0.r + r) * 0.8 } }
            if !q.sel && ppm < q.k.from { out.hidden += 1; continue }
            if !q.sel && clash(x, y) {
                // Two places at one spot (Wallace Bluff and Parker Bend Access): close in, the second steps aside.
                let aside: [(Double, Double)] = ppm < close ? [] : [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1)]
                guard let step = aside.map({ (x + $0.0 * (r + 12), y + $0.1 * (r + 12)) }).first(where: { !clash($0.0, $0.1) }) else { out.hidden += 1; continue }
                (x, y) = step
            }
            out.markers.append(Marker(kind: q.p.shown, x: x, y: y, r: r, place: q.p, selected: q.sel)); taken.append(around(x, y, r))
        }
        for t in scene.towns {
            let x = sx(t.at), y = sy(t.at)
            if !on(x, y) || (ppm < 20 && t.off > 8) || out.markers.contains(where: { hypot($0.x - x, $0.y - y) < $0.r + 4 }) { continue }
            out.towns.append(TownDot(x: x, y: y, name: t.name)); taken.append(around(x, y, 4))
        }

        // 2. The river itself: names stay off it, unless it is so wide on screen that they can sit in it.
        func bandBoxes(_ a: Area) -> [Box] { sample(a.pts, view, w, h, 7).map { around($0.x, $0.y, half + 5) } }
        var line: [Box] = half <= 14 ? sample(scene.river, view, w, h, 7).map { around($0.x, $0.y, half + 1) } : []
        for a in areas { line += bandBoxes(a) }
        func free(_ b: Box) -> Bool {
            if !(b.x0 >= 4 && b.y0 >= 4 && b.x1 <= w - 4 && b.y1 <= h - 4) || taken.contains(where: { hits(b, $0) }) { return false }
            let c = Box(x0: b.x0 + 1, y0: b.y0 + 2, x1: b.x1 - 1, y1: b.y1 - 2)
            if line.contains(where: { hits(c, $0) }) { return false }
            // From far out, names also keep a little air between them.
            let air = Box(x0: b.x0 - 5, y0: b.y0 - 6, x1: b.x1 + 5, y1: b.y1 + 6)
            return far || !out.labels.contains { $0.box.map { hits(air, $0) } ?? false }
        }

        /// A name beside its symbol: right, left, corners, above, below; then further out with a thin leader.
        @discardableResult
        func name(_ text: String, _ x: Double, _ y: Double, _ r: Double, _ face: Typeface, _ tag: Tag = Tag(), force: Bool = false, leaders: Bool? = nil, avoid: [Box] = [], search: Double = 0) -> Bool {
            let lines = wrap(text), lh = face.size * 1.12
            let tw = (lines.map { measure($0, face) }.max() ?? 0) + 2, th = lh * Double(lines.count)
            func nearestEdge(_ b: Box) -> P { P(x: max(b.x0, min(x, b.x1)), y: max(b.y0, min(y, b.y1))) }
            // The thin leader from symbol to name, as small boxes: it may cross the river, never another name or symbol.
            func string(_ b: Box) -> [Box] {
                let e = nearestEdge(b), d = hypot(e.x - x, e.y - y)
                var out: [Box] = [], t = r * 1.42 + 2
                while t < d - 1 { out.append(around(x + ((e.x - x) * t) / d, y + ((e.y - y) * t) / d, 1)); t += 4 }
                return out
            }
            func put(_ b: Box, _ anchor: Anchor, _ lead: Bool) -> Bool {
                if lead { taken += string(b) }
                taken.append(Box(x0: b.x0 - 3, y0: b.y0 - 1, x1: b.x1 + 3, y1: b.y1 + 1))
                let e = nearestEdge(b), dist = hypot(e.x - x, e.y - y), d = dist == 0 ? 1 : dist
                out.labels.append(Label(lines: lines, face: face, x: anchor == .start ? b.x0 : anchor == .end ? b.x1 : (b.x0 + b.x1) / 2, y: b.y0, anchor: anchor, lineHeight: lh,
                                        leader: lead ? (P(x: x + ((e.x - x) * r) / d, y: y + ((e.y - y) * r) / d), e) : nil, box: b, tag: tag))
                return true
            }
            var tries = [(r + 4, false)]
            if leaders ?? far || force { tries += [(r + 18, true), (r + 32, true), (r + 50, true)] }
            var worst: (Box, Anchor, Bool)?
            for (g, lead) in tries {
                let c = g * 0.72
                let spots: [(Double, Double, Anchor)] = [
                    (x + g, y - th / 2, .start), (x - g - tw, y - th / 2, .end), (x + c, y - c - th, .start), (x + c, y + c, .start),
                    (x - c - tw, y - c - th, .end), (x - c - tw, y + c, .end), (x - tw / 2, y - g - th, .middle), (x - tw / 2, y + g, .middle),
                ]
                for (bx, by, anchor) in spots {
                    let b = Box(x0: bx, y0: by, x1: bx + tw, y1: by + th)
                    if free(b) {
                        let s = string(b)
                        if !(lead && s.contains { o in taken.contains { hits(o, $0) } }) && !s.contains(where: { o in avoid.contains { hits(o, $0) } }) { return put(b, anchor, lead) }
                    }
                    if force && worst == nil && b.x0 >= 2 && b.y0 >= 2 && b.x1 <= w - 2 && b.y1 <= h - 2 { worst = (b, anchor, lead) }
                }
            }
            // Too tight beside it: the nearest open ground within `search`, still tied to it by its leader.
            if search > 0 {
                var open: [(d: Double, b: Box)] = []
                for dx in stride(from: -search - tw, through: search, by: 9) {
                    for dy in stride(from: -search - th, through: search, by: 9) {
                        let b = Box(x0: x + dx, y0: y + dy, x1: x + dx + tw, y1: y + dy + th)
                        let d = hypot(max(b.x0 - x, 0, x - b.x1), max(b.y0 - y, 0, y - b.y1))
                        if d > r && d <= search && free(b) { open.append((d, b)) }
                    }
                }
                for (_, o) in open.enumerated().sorted(by: { ($0.element.d, $0.offset) < ($1.element.d, $1.offset) }) {
                    let s = string(o.b)
                    if !s.contains(where: { t in taken.contains { hits(t, $0) } || avoid.contains { hits(t, $0) } }) { return put(o.b, o.b.x1 < x ? .end : o.b.x0 > x ? .start : .middle, true) }
                }
            }
            return worst.map { put($0.0, $0.1, $0.2) } ?? false
        }

        /// A name written along a creek or the river, on the straightest stretch that has room.
        func follow(_ text: String, _ pts: [P], _ face: Typeface, _ gap: Double, _ tag: Tag, count: Int, first: Int) -> Bool {
            let tw = measure(text, face) + 4, q = sample(pts, view, w, h, 6), size = face.size
            for n in 0..<count {
                let i = Int((Double(first + n * 30) / 6).rounded()), j = i + Int((tw / 6).rounded())
                if j >= q.count { break }
                let a = q[i], b = q[j], len = hypot(b.x - a.x, b.y - a.y)
                if len < tw * 0.9 { continue }                        // the line doubles back here, or left the screen
                let nx = -(b.y - a.y) / len, ny = (b.x - a.x) / len
                var lo = 0.0, hi = 0.0
                for k in i...j { let e = (q[k].x - a.x) * nx + (q[k].y - a.y) * ny; lo = min(lo, e); hi = max(hi, e) }
                if hi - lo > 13 { continue }
                for o in [lo - gap - size / 2, hi + gap + size / 2] {
                    let cx = (a.x + b.x) / 2 + nx * o, cy = (a.y + b.y) / 2 + ny * o, ux = (b.x - a.x) / len, uy = (b.y - a.y) / len
                    var boxes: [Box] = [], k = -tw / 2
                    while k <= tw / 2 + 1 { boxes.append(around(cx + ux * k, cy + uy * k, size * 0.52)); k += tw / (tw / size).rounded(.up) }
                    if !boxes.allSatisfy(free) { continue }
                    taken += boxes
                    var angle = atan2(uy, ux)
                    if angle > .pi / 2 { angle -= .pi }
                    if angle < -.pi / 2 { angle += .pi }
                    out.labels.append(Label(lines: [text], face: face, x: cx, y: cy, angle: angle, tag: tag))
                    return true
                }
            }
            return false
        }

        // 3. Names, most important first.
        func label(_ k: Marker, force: Bool = false) {
            guard let p = k.place else { return }
            name(p.name, k.x, k.y, k.r, ["landmark", "shoal", "dock", "lodge"].contains(k.kind) ? .minor : .place, Tag(place: p, selected: k.selected), force: force)
        }
        let chosen = out.markers.first { $0.selected }
        if let chosen { label(chosen, force: true) }
        if let d = out.markers.first(where: { $0.kind == "dam" && $0.place == nil }) { name(scene.damLabel, d.x, d.y, d.r, .dam, force: chosen == nil) }
        // Regulation areas are named before any access point, so a colored band is not left unexplained.
        func nameArea(_ a: Area, search: Double) -> Bool {
            if ppm < 30 || a.pts.isEmpty || (a.toMile - a.fromMile) * ppm < 12 { return true }   // the 100 yards below a dam are named close in; until then a tap names them
            // Its leader never crosses another area's band: red "catch-and-release" must not seem to name the orange water.
            let others = areas.filter { $0.i != a.i }.flatMap(bandBoxes)
            // The middle of the band first, then other spots along it, until the name fits.
            for f in [0.5, 0.35, 0.65, 0.2, 0.8, 0.1, 0.9] {
                let p = a.pts[Int(Double(a.pts.count - 1) * f)], x = sx(p), y = sy(p)
                if on(x, y) && name(a.name, x, y, half + 5, .area, Tag(area: a), avoid: others, search: search) { return true }
            }
            return false
        }
        // Closed water first: of all the names here it is the one that must not be missing.
        for a in areas where a.kind == "closed" { _ = nameArea(a, search: 150) }
        for a in areas.filter({ $0.kind != "closed" && !nameArea($0, search: 0) }) { _ = nameArea(a, search: 150) }
        // "Wildcat Shoals" right beside "Wildcat Shoals Access" says the same thing twice: the shoal keeps its symbol, and its name waits until closer in.
        func twice(_ k: Marker) -> Bool {
            guard ppm < close, k.kind == "shoal" || k.kind == "landmark", let n = k.place?.name else { return false }
            let short = n.hasSuffix("s") ? String(n.dropLast()) : n
            return out.markers.contains { o in o.place.map { $0.i != k.place?.i && $0.name.hasPrefix(short) } ?? false && hypot(o.x - k.x, o.y - k.y) < 60 }
        }
        let picked = out.markers.filter { $0.place != nil && !$0.selected && !twice($0) }
        func labelAll(_ kinds: Set<String>) { for k in picked where kinds.contains(k.kind) { label(k) } }
        // Youth water before ramps: its name is a rule, not only a place.
        labelAll(["youth"])
        labelAll(["dam", "ramp"])
        /// On a line too crooked to write along, the name goes level beside it.
        func beside(_ text: String, _ pts: [P], _ face: Typeface, _ tag: Tag, from: Int) {
            let q = sample(pts, view, w, h, 16)
            for i in stride(from: from, to: min(q.count, from + 40), by: 3) where name(text, q[i].x, q[i].y, 1, face, tag, leaders: false) { return }
        }
        // (Every try is made, so a long river gets its name more than once.)
        let written = [60, 1000, 2000].map { follow(scene.riverName, scene.river, .river, half + 3, Tag(), count: 26, first: $0) }
        if !written.contains(true) { beside(scene.riverName, scene.river, .river, Tag(), from: 8) }
        for t in out.towns { name(t.name, t.x, t.y, 3, .town, leaders: false) }
        for l in scene.lakes where !l.name.isEmpty {
            let tw = measure(l.name, .lake)
            for s in l.label {
                let x = sx(s.at), y = sy(s.at), b = Box(x0: x - tw / 2, y0: y - 9, x1: x + tw / 2, y1: y + 9)
                if s.room * view.s < 2.5 || !free(b) { continue }
                taken.append(b); out.labels.append(Label(lines: [l.name], face: .lake, x: x, y: y, angle: 0, tag: Tag())); break
            }
        }
        let creeks = scene.creeks.enumerated().sorted { a, b in
            let (sa, sb) = (a.element.name == selectedCreek, b.element.name == selectedCreek), (ma, mb) = (a.element.miles ?? 99, b.element.miles ?? 99)
            return sa != sb ? sa : ma != mb ? ma > mb : a.offset < b.offset
        }.map(\.element)
        func nameCreeks(_ list: [Creek]) {
            for c in list {
                let tag = Tag(creek: c.name, selected: c.name == selectedCreek)
                if !follow(c.name, c.pts, .creek, 2, tag, count: 14, first: 12) && (tag.selected || (c.miles ?? 99) >= 10) { beside(c.name, c.pts, .creek, tag, from: 3) }
            }
        }
        nameCreeks(creeks.filter { $0.name == selectedCreek || ($0.miles ?? 99) >= 10 })
        labelAll(["walkin"])
        let most = max(4, Int((w * h / 45000).rounded()))
        for r in scene.roads {
            if out.shields.count >= most { break }
            var done: [P] = []
            let wd = max(20, measure(r.no, .shield) + 11)
            for p in r.lines.flatMap({ sample($0, view, w, h, 24) }) {
                let b = Box(x0: p.x - wd / 2 - 3, y0: p.y - 11, x1: p.x + wd / 2 + 3, y1: p.y + 11)
                if done.contains(where: { hypot($0.x - p.x, $0.y - p.y) < 260 }) || !free(b) { continue }
                done.append(p); taken.append(b); out.shields.append(Shield(x: p.x, y: p.y, w: wd, no: r.no, us: r.kind == "us"))
            }
        }
        labelAll(["dock", "lodge", "shoal"])
        if ppm >= 11 { nameCreeks(creeks.filter { $0.name != selectedCreek && ($0.miles ?? 99) < 10 }) }
        labelAll(["landmark"])
        return out
    }

    // ---------- what a tap means ----------
    /// The place, creek or regulation area under a tap: symbols first, then written names, then the lines themselves.
    static func hit(_ scene: Scene, _ view: Eye, _ w: Double, _ h: Double, _ lay: Layout, _ x: Double, _ y: Double) -> Choice? {
        var place: Choice?, bd = 24.0
        for k in lay.markers { if let p = k.place, hypot(k.x - x, k.y - y) < bd { bd = hypot(k.x - x, k.y - y); place = .place(p.name) } }
        if place != nil && bd < 14 { return place }
        for l in lay.labels {
            if let b = l.box {
                if x > b.x0 - 3 && x < b.x1 + 3 && y > b.y0 - 4 && y < b.y1 + 4 {
                    if let p = l.tag.place { return .place(p.name) }
                    if let a = l.tag.area { return .area(a.i) }
                    if let c = l.tag.creek { return .creek(c) }
                }
            } else if let c = l.tag.creek, hypot(l.x - x, l.y - y) < 40 {
                let a = l.angle ?? 0
                if abs(-sin(a) * (x - l.x) + cos(a) * (y - l.y)) < 12 { return .creek(c) }
            }
        }
        if place != nil { return place }
        let p = P(x: (x - w / 2) / view.s + view.x, y: (y - h / 2) / view.s + view.y)
        // The nearest band; where two are about as near, the stricter one: closed all year, closed for a season, then the rest.
        let bands = lay.areas.filter { $0.pts.count > 1 }.map { (a: $0, d: nearest(on: $0.pts, to: p).d * view.s, loose: $0.kind != "closed" ? 2 : $0.season != nil ? 1 : 0) }
            .filter { $0.d < max(13, lay.half + 5) }
        if let closest = bands.map(\.d).min(), let a = bands.filter({ $0.d <= closest + 6 }).min(by: { ($0.loose, $0.d) < ($1.loose, $1.d) }) { return .area(a.a.i) }
        var near: Choice?, nd = 13.0
        for c in scene.creeks { let d = nearest(on: c.pts, to: p).d * view.s; if d < nd { nd = d; near = .creek(c.name) } }
        return near
    }

    // ---------- what the card says ----------
    /// Public access just above and below a river mile, for a place, a creek mouth or a regulation area.
    static func nearestAccess(_ scene: Scene, _ mile: Double?, not: String? = nil) -> (up: Place?, down: Place?) {
        guard let mile else { return (nil, nil) }
        let list = scene.places.filter { ($0.type == "ramp" || $0.type == "walkin") && $0.mile != nil && $0.name != not }.sorted { ($0.mile!, $0.i) < ($1.mile!, $1.i) }
        return (list.last { $0.mile! <= mile }, list.first { $0.mile! > mile })
    }
    /// Regulation areas at a river mile, those in force that day first. Miles are approximate, so a place close to either end is `edge`, never plainly in or out.
    static func areasAt(_ scene: Scene, _ mile: Double?, _ day: String) -> [(area: Area, edge: Bool, now: Bool)] {
        guard let mile else { return [] }
        let all = scene.areas.filter { mile >= $0.fromMile - 0.25 && mile <= $0.toMile + 0.25 }
            .map { (area: $0, edge: mile < $0.fromMile + 0.1 || mile > $0.toMile - 0.1, now: inSeason($0.season, day)) }
        return all.filter(\.now) + all.filter { !$0.now }
    }
}

extension RiverChart.Season {
    private static let days = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    /// Dates that can't be read count as none, so the rule shows all year instead of vanishing.
    init?(_ v: Any?) {
        func isDay(_ d: String) -> Bool {
            let p = d.split(separator: "-", omittingEmptySubsequences: false)
            guard d.utf8.count == 5, p.count == 2, p.allSatisfy({ $0.utf8.count == 2 && $0.utf8.allSatisfy { (48...57).contains($0) } }), let m = Int(p[0]), let n = Int(p[1]), (1...12).contains(m) else { return false }
            return n >= 1 && n <= Self.days[m - 1]
        }
        guard let l = v as? [Any], l.count == 2, let a = l[0] as? String, let b = l[1] as? String, isDay(a), isDay(b) else { return nil }
        self.init(from: a, to: b)
    }
}
