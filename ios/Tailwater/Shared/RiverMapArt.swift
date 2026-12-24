import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Colors, symbols, lettering and the ground of the river map. Same values as the web app's map.js, mapdraw.js and app.css.

/// The map's inks: paper by day, the same map on slate when the device is in dark mode.
struct Ink {
    let land, water, shore, creek, us, ar, lane, halo, glow, bar: Color
    let text, textHalo, minor, waterText, lakeText, lakeHalo, selected, lead, townEdge: Color
    let shield, shieldEdge, usShield, usEdge, usText, ring, ringEdge, hint, hintText: Color
    private let areas: [String: Color]
    func area(_ kind: String) -> Color { areas[kind] ?? areas["cr"]! }

    static let paper = Ink(
        land: rgb(0xEBE3D3), water: rgb(0x5D9FB3), shore: rgb(0x3F7F94), creek: rgb(0x6AA5B6), us: rgb(0x4A4437), ar: rgb(0x7B7363), lane: rgb(0xC0B49B), halo: rgb(0xF6F0E3), glow: rgb(0xFFFAF0), bar: rgb(0xFFFAF0),
        text: rgb(0x2B2A25), textHalo: rgb(0xF3ECDD), minor: rgb(0x4B473D), waterText: rgb(0x1F5F73), lakeText: rgb(0x174A5A), lakeHalo: rgb(0xDFEAEA), selected: .black, lead: rgb(0x6B6455), townEdge: rgb(0x2B2A25),
        shield: rgb(0xFFFAF0), shieldEdge: rgb(0x6B6455), usShield: rgb(0x4A4437), usEdge: rgb(0xFFFAF0), usText: rgb(0xFFFAF0), ring: rgb(0xFFFAF0, 0.75), ringEdge: rgb(0x2B2A25), hint: rgb(0xF6F0E3, 0.9), hintText: rgb(0x4B473D), areas: MapKey.areaColors)
    static let slate = Ink(
        land: rgb(0x19212A), water: rgb(0x3F86A3), shore: rgb(0x74B6CE), creek: rgb(0x47859C), us: rgb(0xA89F8B), ar: rgb(0x6F7478), lane: rgb(0x3B444E), halo: rgb(0x10161C), glow: rgb(0xF2EAD8), bar: rgb(0x19212A),
        text: rgb(0xF1ECE0), textHalo: rgb(0x141A21), minor: rgb(0xC3C1B8), waterText: rgb(0x93CFE4), lakeText: rgb(0xD8EEF5), lakeHalo: rgb(0x23566B), selected: .white, lead: rgb(0x9A9688), townEdge: rgb(0x141A21),
        shield: rgb(0x2A323B), shieldEdge: rgb(0xA89F8B), usShield: rgb(0xE9E1CF), usEdge: rgb(0x141A21), usText: rgb(0x2B2A25), ring: rgb(0xF2EAD8, 0.3), ringEdge: rgb(0xFFFAF0), hint: rgb(0x10161C, 0.9), hintText: rgb(0xB9C0C4),
        areas: ["closed": rgb(0xFF5563), "cr": rgb(0xFF6F79), "seasonal": rgb(0xFF9F45), "special": rgb(0xBB93F2)])

    /// The app itself is always dark, so the map asks the device: paper when it is in light mode, slate when it is in dark mode.
    @MainActor static var forDevice: Ink {
        #if os(macOS)
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .slate : .paper
        #elseif os(watchOS)
        return .slate
        #else
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        return (screen?.traitCollection ?? .current).userInterfaceStyle == .light ? .paper : .slate
        #endif
    }
}

func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity)
}

/// What each symbol and band stands for.
enum MapKey {
    static let places = ["ramp": "Boat ramp", "walkin": "Walk-in access", "shoal": "Shoal", "youth": "Youth fishing area", "dock": "Trout dock", "lodge": "Lodging", "landmark": "Landmark", "dam": "Dam"]
    static let areas = ["closed": "Closed to fishing and wading", "cr": "Catch-and-release", "seasonal": "Seasonal catch-and-release", "special": "Special regulations"]
    static let areaColors = ["closed": rgb(0x7C1622), "cr": rgb(0xD63F4C), "seasonal": rgb(0xE8862A), "special": rgb(0x8A55C8)]
    private static let colors = ["ramp": rgb(0x24506B), "walkin": rgb(0xA4372A), "shoal": rgb(0x2F8F86), "youth": rgb(0xB67A00), "dock": rgb(0x7A5A2B), "lodge": rgb(0x7A5A2B), "creek": rgb(0x4F93A8), "dam": rgb(0x3A352C)]
    static func color(_ kind: String) -> Color { colors[kind] ?? rgb(0x6B6455) }
    static func area(_ kind: String) -> Color { areaColors[kind] ?? areaColors["cr"]! }
}

// MARK: - symbols

extension Path {
    /// A path in the web app's own notation. Only what its symbols use: capital M, L, H, V, C, S, Q and Z.
    init(svg: String) {
        self.init()
        var numbers: [Double] = [], command: Character = "M", text = ""
        var at = CGPoint.zero, control: CGPoint?
        func number() { if let n = Double(text) { numbers.append(n) }; text = "" }
        func draw(_ path: inout Path) {
            defer { numbers = [] }
            var n = numbers[...]
            func point() -> CGPoint { CGPoint(x: n.removeFirst(), y: n.removeFirst()) }
            if command == "Z" { path.closeSubpath(); return }
            while !n.isEmpty {
                var last: CGPoint?
                switch command {
                case "M": at = point(); path.move(to: at); command = "L"
                case "H": at.x = n.removeFirst(); path.addLine(to: at)
                case "V": at.y = n.removeFirst(); path.addLine(to: at)
                case "C", "S":
                    let first = command == "C" ? point() : control.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at
                    let second = point()
                    at = point(); last = second
                    path.addCurve(to: at, control1: first, control2: second)
                case "Q": let c = point(); at = point(); path.addQuadCurve(to: at, control: c)
                default: at = point(); path.addLine(to: at)
                }
                control = last
            }
        }
        for c in svg {
            if c.isLetter { number(); draw(&self); command = c }
            else if c == " " { number() }
            else if c == "-" || (c == "." && text.contains(".")) { number(); text = String(c) }
            else { text.append(c) }
        }
        number(); draw(&self)
    }
}

private enum Symbols {
    static let cream = rgb(0xFFFAF0)
    static let dam = Path(svg: "M-6-6V6M-2-6V6M2-6V6M6-6V6")
    static let creek = Path(svg: "M-10 6C-6-2-3 7 1-1S7-5 10-8")
    static let shoal = Path(svg: "M0-7L7 0L0 7L-7 0Z")
    static let triangle = Path(svg: "M0-11.5L11.5 9.5H-11.5Z")
    static let solid = ["ramp": Path(svg: "M-6 2.2H6L4 5.6H-4ZM-.6 0V-6L4 0Z"),
                        "youth": Path(svg: "M0-6.6L1.9-2.3L6.5-1.9L3 1.1L4.1 5.7L0 3.2L-4.1 5.7L-3 1.1L-6.5-1.9L-1.9-2.3Z")]
    static let lines = ["walkin": Path(svg: "M0-1V3L-2.4 7M0 3L2.4 7M-2.8 1.6L0-.4L2.8 1.6"),
                        "dock": Path(svg: "M-6-2.5H6M-4-2.5V5M0-2.5V5M4-2.5V5"),
                        "lodge": Path(svg: "M-6 5V-4M-6 2H6V5M6 2V0Q6-1.5 4-1.5H-2V2")]
    static let pin: Path = {
        var p = Path()
        p.move(to: .zero); p.addLine(to: CGPoint(x: -8, y: -15))
        let c = CGPoint(x: 0, y: -19.12), a = atan2(4.12, 8.0)
        p.addArc(center: c, radius: 9, startAngle: .radians(.pi - a), endAngle: .radians(2 * .pi + a), clockwise: false)
        p.closeSubpath()
        return p
    }()
    static func circle(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)) }
}

extension GraphicsContext {
    private func moved(to p: CGPoint, _ unit: Double) -> GraphicsContext { var c = self; c.translateBy(x: p.x, y: p.y); c.scaleBy(x: unit, y: unit); return c }

    /// One map symbol with its middle at `p`, about 22 units across.
    func mapSymbol(_ kind: String, at p: CGPoint, unit: Double = 1) {
        let c = moved(to: p, unit), color = MapKey.color(kind), cream = Symbols.cream
        func shape(_ path: Path) { c.fill(path, with: .color(color)); c.stroke(path, with: .color(cream), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round)) }
        switch kind {
        case "dam": shape(Path(roundedRect: CGRect(x: -10, y: -6, width: 20, height: 12), cornerRadius: 2)); c.stroke(Symbols.dam, with: .color(cream), lineWidth: 1)
        case "shoal": shape(Symbols.shoal)
        case "creek": c.stroke(Symbols.creek, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        case "ramp", "youth": shape(Symbols.circle(10.5))
        case "walkin":
            shape(Symbols.triangle)
            c.fill(Path(ellipseIn: CGRect(x: -1.7, y: -4.9, width: 3.4, height: 3.4)), with: .color(cream))
        case "dock", "lodge": shape(Path(roundedRect: CGRect(x: -10, y: -10, width: 20, height: 20), cornerRadius: 4))
        default: c.fill(Symbols.circle(4), with: .color(cream)); c.stroke(Symbols.circle(4), with: .color(color), lineWidth: 2)
        }
        if let s = Symbols.solid[kind] { c.fill(s, with: .color(cream)) }
        if let l = Symbols.lines[kind] { c.stroke(l, with: .color(cream), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)) }
    }

    /// A saved spot, its point at `p`.
    /// A saved spot; `offered` = one that isn't saved yet.
    func mapPin(at p: CGPoint, offered: Bool = false) {
        let c = moved(to: p, 1), violet = rgb(0x8A3FD1)
        c.fill(Symbols.pin, with: .color(offered ? .white : violet)); c.stroke(Symbols.pin, with: .color(offered ? violet : .white), lineWidth: offered ? 2.5 : 1.5)
    }
}

/// The symbol in front of a place in lists, cards and the key: the same one the map uses.
struct MapBadge: View {
    let kind: String
    var size: CGFloat = 22
    var body: some View {
        Canvas { c, s in c.mapSymbol(kind, at: CGPoint(x: s.width / 2, y: s.height / 2), unit: s.width / 24) }
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// The color bar of a regulation area. Closed water is barred, as on the map.
struct AreaBar: View {
    let kind: String
    var width: CGFloat = 6, height: CGFloat = 36
    var body: some View {
        Canvas { c, s in
            c.clip(to: Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 3))
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(MapKey.area(kind)))
            guard kind == "closed" else { return }
            for p in stride(from: 4, to: max(s.width, s.height), by: 6) {
                c.fill(Path(s.width > s.height ? CGRect(x: p, y: 0, width: 2, height: s.height) : CGRect(x: 0, y: p, width: s.width, height: 2)), with: .color(Symbols.cream))
            }
        }
        .frame(width: width, height: height).accessibilityHidden(true)
    }
}

// MARK: - lettering

/// A map name as an outline, so that it can have the halo that keeps lines from cutting through it, at any angle. Map names keep the
/// size they were placed for, whatever the device's text size; the cards and lists follow it.
struct Lettering {
    /// From the left end of its baseline.
    let path: Path
    let width, middle: Double

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: Lettering] = [:]

    static func of(_ text: String, _ face: RiverChart.Typeface, bold: Bool = false) -> Lettering {
        let key = "\(face.rawValue)|\(bold)|\(text)"
        lock.lock()
        defer { lock.unlock() }
        if let l = made[key] { return l }
        let l = Lettering(text, font(face, bold: bold))
        made[key] = l
        return l
    }
    static func width(_ text: String, _ face: RiverChart.Typeface) -> Double { of(text, face).width }

    private init(_ text: String, _ font: CTFont) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        var p = Path()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0 else { continue }
            // The system stands in another font for a character this one doesn't have.
            let own = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String]
            let used = own.map { $0 as! CTFont } ?? font
            var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &at)
            for i in 0..<n {
                var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at[i].x, ty: -at[i].y)
                if let g = CTFontCreatePathForGlyph(used, glyphs[i], &flip) { p.addPath(Path(g)) }
            }
        }
        path = p
        width = CTLineGetTypographicBounds(line, nil, nil, nil)
        middle = Double(CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
    }

    private static func font(_ face: RiverChart.Typeface, bold: Bool) -> CTFont {
        #if os(macOS)
        typealias Native = NSFont
        #else
        typealias Native = UIFont
        #endif
        let weight: Native.Weight = switch face {
        case .dam, .town, .area, .shield: .bold
        case .place, .river, .lake: bold ? .bold : .semibold
        case .minor, .creek: bold ? .bold : .medium
        }
        let serif = [.town, .creek, .river, .lake].contains(face), italic = [.creek, .river, .lake].contains(face)
        let base = Native.systemFont(ofSize: face.size, weight: weight)
        var d = base.fontDescriptor
        if serif { d = d.withDesign(.serif) ?? d }
        #if os(macOS)
        if italic { d = d.withSymbolicTraits(d.symbolicTraits.union(.italic)) }
        return (NSFont(descriptor: d, size: face.size) ?? base) as CTFont
        #else
        if italic { d = d.withSymbolicTraits(d.symbolicTraits.union(.traitItalic)) ?? d }
        return UIFont(descriptor: d, size: face.size) as CTFont
        #endif
    }
}

// MARK: - the ground

/// The setting as paths in metres, made once: moving and zooming only draws them through another transform.
final class RiverGround {
    /// A piece of the ground and the box around it, so that what is off the screen isn't drawn.
    private struct Piece {
        let path: Path, box: CGRect
        init(_ lines: [[RiverChart.P]], closed: Bool) {
            var p = Path()
            for l in lines where !l.isEmpty {
                p.move(to: CGPoint(x: l[0].x, y: l[0].y))
                for q in l.dropFirst() { p.addLine(to: CGPoint(x: q.x, y: q.y)) }
                if closed { p.closeSubpath() }
            }
            path = p
            box = p.boundingRect.insetBy(dx: -300, dy: -300)
        }
    }
    /// Everything at one level of detail.
    private struct Detail {
        let lakes, wide, banks, river, lanes, us, ar: [Piece]
        let creeks: [(creek: RiverChart.Creek, pieces: [Piece])]
        init(_ s: RiverChart.Scene, step: Double) {
            func thin(_ l: [RiverChart.P]) -> [RiverChart.P] {
                guard step > 0, let first = l.first, let last = l.last else { return l }
                var out = [first]
                for p in l where hypot(p.x - out[out.count - 1].x, p.y - out[out.count - 1].y) >= step { out.append(p) }
                if out[out.count - 1] != last { out.append(last) }
                return out
            }
            func shapes(_ all: [[[RiverChart.P]]]) -> [Piece] { all.map { Piece($0.map(thin), closed: true) } }
            func lines(_ all: [[RiverChart.P]]) -> [Piece] {
                all.map(thin).flatMap { l in stride(from: 0, to: max(l.count - 1, 1), by: 150).map { Piece([Array(l[$0..<min($0 + 151, l.count)])], closed: false) } }
            }
            lakes = shapes(s.lakes.map(\.rings)); wide = shapes(s.wide.map { [$0] }); banks = shapes(s.banks)
            river = lines([s.river].filter { !$0.isEmpty }); lanes = lines(s.lanes.filter { !$0.isEmpty })
            us = lines(s.roads.filter { $0.kind == "us" }.flatMap(\.lines).filter { !$0.isEmpty }); ar = lines(s.roads.filter { $0.kind != "us" }.flatMap(\.lines).filter { !$0.isEmpty })
            creeks = s.creeks.map { ($0, lines([$0.pts])) }
        }
    }

    let scene: RiverChart.Scene
    private let near, far: Detail
    private let areas: [(area: RiverChart.Area, path: Path)]

    init(_ scene: RiverChart.Scene) {
        self.scene = scene
        near = Detail(scene, step: 0); far = Detail(scene, step: 40)
        // Closed water last, so nothing can cover it.
        areas = (scene.areas.filter { $0.kind != "closed" } + scene.areas.filter { $0.kind == "closed" }).filter { $0.pts.count > 1 }.map { ($0, Piece([$0.pts], closed: false).path) }
    }

    /// Land, lakes, creeks, the river at its true width, regulation bands and roads.
    func draw(_ context: GraphicsContext, _ size: CGSize, _ eye: RiverChart.Eye, chosen: RiverChart.Choice?, ink: Ink, day: String) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ink.land))
        let s = eye.s, px = 1 / s, ppm = s * RiverChart.mile
        let d = s < 0.012 ? far : near   // from far out, 40 metres is less than half a point
        var c = context
        c.translateBy(x: size.width / 2 - eye.x * s, y: size.height / 2 - eye.y * s)
        c.scaleBy(x: s, y: s)
        let screen = CGRect(x: eye.x - size.width / 2 / s, y: eye.y - size.height / 2 / s, width: size.width / s, height: size.height / s).insetBy(dx: -30 * px, dy: -30 * px)
        func style(_ w: Double, _ cap: CGLineCap = .round, _ dash: [Double] = []) -> StrokeStyle { StrokeStyle(lineWidth: w * px, lineCap: cap, lineJoin: .round, dash: dash.map { CGFloat($0 * px) }) }
        func fill(_ all: [Piece], _ color: Color) { for p in all where p.box.intersects(screen) { c.fill(p.path, with: .color(color), style: FillStyle(eoFill: true)) } }
        func stroke(_ all: [Piece], _ color: Color, _ w: Double) { for p in all where p.box.intersects(screen) { c.stroke(p.path, with: .color(color), style: style(w)) } }

        if ppm >= 45 { stroke(d.lanes, ink.lane, ppm > 150 ? 2.4 : 1.4) }
        let wide = scene.width * s, line = max(4, min(wide * 0.5, 14))
        stroke(d.river, ink.shore, line + 1.6)   // under the lakes, so no bank line runs through them
        fill(d.lakes, ink.water); stroke(d.lakes, ink.shore, 0.8)
        for (creek, pieces) in d.creeks {
            let on = chosen == .creek(creek.name)
            if on { stroke(pieces, ink.glow, 7) }
            stroke(pieces, on ? ink.shore : ink.creek, on ? 3.5 : (creek.miles ?? 99) >= 25 ? 2.4 : (creek.miles ?? 9) >= 8 ? 1.7 : 1.2)
        }
        fill(d.wide, ink.water)
        // Regulation areas: a colored band along both banks, with the river drawn over it.
        // Out of season it is dashed; water closed to fishing is barred across, so it never reads as just another color.
        let today = Set(RiverChart.areasOn(scene, day).map(\.i)), shown = areas.filter { today.contains($0.area.i) }
        for (a, path) in shown {
            let w = max(line, wide), closed = a.kind == "closed", now = RiverChart.inSeason(a.season, day)
            if chosen == .area(a.i) { c.stroke(path, with: .color(ink.glow), style: style(w + (closed ? 22 : 18))) }
            c.stroke(path, with: .color(ink.area(a.kind)), style: style(w + (closed ? 13 : 9), .butt, now ? [] : [9, 7]))
            if closed && now { c.stroke(path, with: .color(ink.bar), style: style(w + 13, .butt, [3, 9])) }
        }
        if !d.banks.isEmpty { stroke(d.banks, ink.shore, 1.4); fill(d.banks, ink.water) }
        if wide < 9 || d.banks.isEmpty { stroke(d.river, ink.water, line) }
        // Close in, water wider than the river's usual width would cover the band and look open: there the closure lies on the water too.
        for (a, path) in shown where a.kind == "closed" && RiverChart.inSeason(a.season, day) && (a.season == nil || wide >= 14) {
            c.stroke(path, with: .color(ink.area("closed")), style: style(9, .butt)); c.stroke(path, with: .color(ink.bar), style: style(9, .butt, [3, 6]))
        }
        for (pieces, color, w) in [(d.ar, ink.ar, 1.8), (d.us, ink.us, 2.8)] { stroke(pieces, ink.halo, w + 2); stroke(pieces, color, w) }
    }
}

extension RiverChart.Layout {
    /// Symbols, names, towns and road numbers, where RiverChart.layout put them.
    func draw(_ c: GraphicsContext, _ ink: Ink) {
        func write(_ l: Lettering, _ x: Double, _ baseline: Double, _ color: Color, halo: Color?, turned angle: Double = 0, about p: CGPoint = .zero) {
            var c = c
            if angle != 0 { c.translateBy(x: p.x, y: p.y); c.rotate(by: .radians(angle)); c.translateBy(x: -p.x, y: -p.y) }
            c.translateBy(x: x, y: baseline)
            if let halo { c.stroke(l.path, with: .color(halo), style: StrokeStyle(lineWidth: 3.2, lineJoin: .round)) }
            c.fill(l.path, with: .color(color))
        }
        for l in labels {
            guard let (a, b) = l.leader else { continue }
            c.stroke(Path { $0.move(to: CGPoint(x: a.x, y: a.y)); $0.addLine(to: CGPoint(x: b.x, y: b.y)) }, with: .color(ink.lead), lineWidth: 1)
        }
        for t in towns {
            let dot = Path(ellipseIn: CGRect(x: t.x - 4, y: t.y - 4, width: 8, height: 8))
            c.fill(dot, with: .color(rgb(0xE0952E))); c.stroke(dot, with: .color(ink.townEdge), lineWidth: 1.2)
        }
        for r in shields {
            let box = Path(roundedRect: CGRect(x: r.x - r.w / 2, y: r.y - 8.5, width: r.w, height: 17), cornerRadius: 8.5)
            c.fill(box, with: .color(r.us ? ink.usShield : ink.shield)); c.stroke(box, with: .color(r.us ? ink.usEdge : ink.shieldEdge), lineWidth: 1.2)
            let l = Lettering.of(r.no, .shield)
            write(l, r.x - l.width / 2, r.y + l.middle, r.us ? ink.usText : ink.text, halo: nil)
        }
        for n in labels {
            let color: Color
            if n.tag.selected { color = ink.selected } else if let a = n.tag.area { color = ink.area(a.kind) } else {
                switch n.face {
                case .minor: color = ink.minor
                case .creek, .river: color = ink.waterText
                case .lake: color = ink.lakeText
                default: color = ink.text
                }
            }
            let halo = n.face == .lake ? ink.lakeHalo : ink.textHalo
            if let angle = n.angle {
                let l = Lettering.of(n.lines[0], n.face, bold: n.tag.selected)
                write(l, n.x - l.width / 2, n.y + l.middle, color, halo: halo, turned: angle, about: CGPoint(x: n.x, y: n.y))
            } else {
                for (i, text) in n.lines.enumerated() {
                    let l = Lettering.of(text, n.face, bold: n.tag.selected)
                    write(l, n.x - (n.anchor == .start ? 0 : n.anchor == .end ? l.width : l.width / 2), n.y + n.lineHeight * Double(i) + n.face.size * 0.88, color, halo: halo)
                }
            }
        }
        for k in markers.reversed() {
            let p = CGPoint(x: k.x, y: k.y)
            if k.selected {
                let ring = Path(ellipseIn: CGRect(x: k.x - 20, y: k.y - 20, width: 40, height: 40))
                c.fill(ring, with: .color(ink.ring)); c.stroke(ring, with: .color(ink.ringEdge), lineWidth: 2)
            }
            c.mapSymbol(k.kind, at: p, unit: k.selected ? 1.25 : k.r / (RiverChart.kinds[k.kind]?.r ?? 11))
        }
    }
}

/// The map as a picture, for a screen nobody touches (Apple TV). `scale` makes its names and symbols larger, to be read from a couch.
struct RiverMapPicture: View {
    let ground: RiverGround
    var stretch: RiverChart.Section?
    var names = true
    var scale: CGFloat = 1
    let ink: Ink
    let day: String

    var body: some View {
        Canvas { context, size in
            var c = context
            c.scaleBy(x: scale, y: scale)
            let s = ground.scene, box = CGSize(width: size.width / scale, height: size.height / scale)
            let eye = RiverChart.fit(stretch.map { RiverChart.stretch(s, from: $0.from, to: $0.to) } ?? s.river, box.width, box.height, pad: names ? 46 : 12, buttons: false)
            ground.draw(c, box, eye, chosen: nil, ink: ink, day: day)
            var lay = RiverChart.layout(s, eye, box.width, box.height, day: day, measure: Lettering.width)
            if !names { lay.labels = []; lay.shields = []; lay.towns = [] }
            lay.draw(c, ink)
        }
        .accessibilityLabel("\(ground.scene.riverName) map")
    }
}
