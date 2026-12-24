import SwiftUI

/// What the river map shows and how fingers move it. The screen (RiverMapView) only draws this.
@MainActor @Observable
final class RiverMapModel {
    let river: String
    private(set) var scene: RiverChart.Scene
    @ObservationIgnored private var drawn: RiverGround?
    var ground: RiverGround {
        if let g = drawn, g.scene === scene { return g }
        let g = RiverGround(scene)
        drawn = g
        return g
    }

    private(set) var size = CGSize.zero
    /// What is on the screen, and the view the names were placed for: while a finger slides the map the names slide with it.
    private(set) var eye: RiverChart.Eye?
    private(set) var placed: RiverChart.Eye?
    /// Still showing a whole river or stretch, so a new size (a turned or opened phone) fits it again.
    private(set) var fitted = true
    /// Nobody has moved the map by hand: at most it slid aside for a card. A new size then shows the whole river again too.
    @ObservationIgnored private var untouched = true
    /// How many buttons stand at the right: one more once a spot can be saved where the person is.
    var buttons = 5
    /// 0 = the whole river, then its stretches.
    private(set) var section = 0
    private(set) var choice: RiverChart.Choice?
    /// How much of the map the card covers.
    var card = CGSize.zero
    /// The "Save a spot" button is on: the next tap saves, whatever is under it.
    var placing = false { didSet { if placing { close() } } }
    /// Where a tap found nothing to open: the card offers to save the spot. Nothing is kept until its button is pressed.
    private(set) var offered: [Double]?
    var day: String

    /// A place to bring into the open part of the map once its card is up. `length` = metres of water it covers.
    struct Target: Equatable { let at: RiverChart.P, closer: Bool, length: Double, turn: Int; var again = false }
    private(set) var target: Target?
    /// What the open card is about, to find it again when the map's size changes.
    @ObservationIgnored private var aim: Target?
    private var turn = 0

    init(river: String, scene: RiverChart.Scene, day: String) {
        self.river = river; self.scene = scene; self.day = day
    }

    private var w: Double { size.width }
    private var h: Double { size.height }
    /// On a tablet, a computer or an opened iPhone Duo the card stands at the left; on a phone it lies along the bottom.
    var cardAtSide: Bool { w >= 640 }

    // MARK: - the view

    func use(_ new: RiverChart.Scene) {
        guard new !== scene else { return }
        // The server's copy is fetched every hour, mostly unchanged: an open card stays, unless its subject is gone.
        let kept: Bool
        switch choice {
        case .place(let n)?: kept = new.places.contains { $0.name == n }
        case .creek(let n)?: kept = new.creeks.contains { $0.name == n }
        case .area(let i)?: kept = new.areas.indices.contains(i) && scene.areas.indices.contains(i) && new.areas[i].name == scene.areas[i].name
        case nil: kept = true
        }
        scene = new
        if section > new.sections.count { section = 0 }
        if !kept { close() }
        if fitted { showHome() } else if let e = eye { show(clamp(e)) }
    }

    func resize(_ new: CGSize) {
        guard new != size, new.width > 0, new.height > 0 else { return }
        // Showing all of it before: all of it again. Otherwise the same spot stays in the middle, unless the phone was opened
        // or turned while the map was only slid, not zoomed: then a part of the river would be cut off.
        let wide: Double = new.width, high: Double = new.height
        let turned = w > 0 && (wide > w * 1.25 || w > wide * 1.25 || high > h * 1.25 || h > high * 1.25)
        let slid = eye.map { turned && $0.s <= home.s * 1.02 } ?? true
        let whole = slid || untouched && (aim == nil || turned)   // a line of text that comes or goes must not move the map under a card
        size = new
        if let e = eye, !whole { show(clamp(e)) } else {
            showHome()
            // Beside an open card there is room for the whole river too, on any screen wide enough to have one at the side.
            let card = 342.0
            if aim != nil, cardAtSide, w - card >= 280 {
                let f = RiverChart.fit(homeLine, w - card, h, corners: true)
                show(RiverChart.Eye(x: f.x - card / 2 / f.s, y: f.y, s: f.s))
            }
        }
        if let a = aim, untouched || turned {   // the card has a new place: what it is about must not be under it
            turn += 1
            target = Target(at: a.at, closer: false, length: a.length, turn: turn, again: true)
        } else if aim == nil, !riverShows { showHome() }
    }
    private var riverShows: Bool {
        guard let e = eye else { return false }
        let x = w / 2 / e.s, y = h / 2 / e.s
        return zip(scene.river, scene.river.dropFirst()).contains { a, b in
            // The part of this piece that lies between the left and right edges, then between the top and the bottom.
            var from = 0.0, to = 1.0
            for (p, d, far) in [(a.x - e.x, b.x - a.x, x), (a.y - e.y, b.y - a.y, y)] {
                if d == 0 { if abs(p) > far { return false } } else {
                    let s = (-far - p) / d, t = (far - p) / d
                    from = max(from, min(s, t)); to = min(to, max(s, t))
                }
            }
            return from <= to
        }
    }

    // MARK: - the buttons

    /// How many buttons stand under each other, above the card or the hint at the bottom. The rest stand in a second column, never behind them.
    var buttonRows: Int { h == 0 ? buttons : min(buttons, max(1, Int((h - max(24, cardAtSide ? 0 : card.height) - 6) / 46))) }
    private var buttonColumns: Int { (buttons + buttonRows - 1) / buttonRows }
    private var buttonsW: Double { RiverChart.buttonsW + 46 * Double(buttonColumns - 1) }
    private var toolsH: Double { buttonColumns == 1 ? RiverChart.buttonsH : 16 + 46 * Double(buttonRows) }
    /// Where the "Save a spot" button starts: beside a card at the left, or after the north arrow.
    var saveX: Double { cardAtSide && card.width > 0 ? card.width + 24 : 38 }
    /// The tallest card along the bottom that leaves three buttons above it.
    var tallestCard: Double { cardAtSide ? h - 24 : max(120, min(h * 0.52, h - 148)) }

    private func clamp(_ e: RiverChart.Eye) -> RiverChart.Eye {
        let whole = RiverChart.fit(scene.river, w, h)
        let s: Double = min(Self.closest, max(min(whole.s * 0.8, eye?.s ?? .infinity), e.s))
        // Far enough past the river's ends that a place there can stand clear of its card.
        func hold(_ v: Double, _ all: [Double], _ room: Double) -> Double {
            let past = max(1500, room / 4 / s)
            return min(max(v, (all.min() ?? v) - past), (all.max() ?? v) + past)
        }
        return RiverChart.Eye(x: hold(e.x, scene.river.map(\.x), w), y: hold(e.y, scene.river.map(\.y), h), s: s)
    }
    private static let closest = 700 / RiverChart.mile

    private func show(_ e: RiverChart.Eye) { eye = e; placed = e; fitted = false }
    /// The whole river, or the stretch that is chosen.
    private var homeLine: [RiverChart.P] {
        let s = section > 0 ? scene.sections[section - 1] : nil
        return s.map { RiverChart.stretch(scene, from: $0.from, to: $0.to) } ?? scene.river
    }
    private var home: RiverChart.Eye { clamp(RiverChart.fit(homeLine, w, h, corners: true)) }
    func showHome() {
        guard w > 0 else { return }
        show(home)
        fitted = true; untouched = true
    }
    func choose(section i: Int) { section = i; close(); showHome() }

    func ground(at p: CGPoint) -> RiverChart.P? { eye.map { RiverChart.P(x: (p.x - w / 2) / $0.s + $0.x, y: (p.y - h / 2) / $0.s + $0.y) } }
    func screen(_ c: [Double]) -> CGPoint? {
        let p = scene.w(c[0], c[1])
        return eye.map { CGPoint(x: (p.x - $0.x) * $0.s + w / 2, y: (p.y - $0.y) * $0.s + h / 2) }
    }

    /// One finger slides the map.
    func slide(_ dx: Double, _ dy: Double) {
        guard let e = eye else { return }
        eye = clamp(RiverChart.Eye(x: e.x - dx / e.s, y: e.y - dy / e.s, s: e.s)); fitted = false; untouched = false
    }
    /// Zooms about a point of the screen, which stays where it is.
    func zoom(_ f: Double, about p: CGPoint) {
        guard let e = eye, let g = ground(at: p) else { return }
        let s = clamp(RiverChart.Eye(x: e.x, y: e.y, s: e.s * f)).s
        show(clamp(RiverChart.Eye(x: g.x - (p.x - w / 2) / s, y: g.y - (p.y - h / 2) / s, s: s)))
        untouched = false
    }
    /// The + and − buttons: about the place whose card is open, which would slide under a button otherwise, or the middle.
    func zoom(_ f: Double) {
        if let a = aim, let e = eye {
            let p = CGPoint(x: (a.at.x - e.x) * e.s + w / 2, y: (a.at.y - e.y) * e.s + h / 2)
            if p.x > 0, p.x < w, p.y > 0, p.y < h { return zoom(f, about: p) }
        }
        zoom(f, about: CGPoint(x: w / 2, y: h / 2))
    }
    /// The fingers have left: the names are placed again.
    func settle() { placed = eye }

    // MARK: - names

    private struct Key: Equatable { let eye: RiverChart.Eye, size: CGSize, choice: RiverChart.Choice?, card: CGSize, day: String, scene: ObjectIdentifier, placing: Bool, buttons: Int }
    @ObservationIgnored private var names: (key: Key, layout: RiverChart.Layout)?
    var layout: RiverChart.Layout? {
        guard let e = placed, w > 0 else { return nil }
        let key = Key(eye: e, size: size, choice: choice, card: card, day: day, scene: ObjectIdentifier(scene), placing: placing, buttons: buttons)
        if let n = names, n.key == key { return n.layout }
        // Names stay clear of the buttons, the scale, the hint, the north arrow and the card.
        var clear: [RiverChart.Box] = [
            .init(x0: w - buttonsW, y0: 0, x1: w, y1: min(h, toolsH)), .init(x0: 0, y0: h - 34, x1: w < 500 ? w : 150, y1: h),
            .init(x0: w - 290, y0: h - 32, x1: w, y1: h), .init(x0: 0, y0: 0, x1: 34, y1: 44), .init(x0: saveX - 4, y0: 0, x1: saveX + (placing ? RiverChart.saveW : 152), y1: RiverChart.saveH),
        ]
        if card.height > 0 {
            let edge = cardAtSide ? 12.0 : 0
            clear.append(.init(x0: edge, y0: h - edge - card.height, x1: edge + card.width, y1: h - edge))
        }
        let l = RiverChart.layout(scene, e, w, h, chosen: choice, keepClear: clear, day: day, measure: Lettering.width)
        names = (key, l)
        return l
    }

    // MARK: - choosing

    func close() {
        choice = nil; target = nil; aim = nil; offered = nil; card = .zero
        if untouched, !fitted { showHome() }   // the map only made room for the card
    }

    /// `closer` = from a list, where the place may be only a speck on the map.
    func choose(_ c: RiverChart.Choice, closer: Bool = false) {
        var pts: [RiverChart.P] = [], length = 0.0
        choice = c; offered = nil
        switch c {
        case .place(let n): pts = scene.places.first { $0.name == n }?.at.map { [$0] } ?? []
        case .creek(let n):
            guard let creek = scene.creeks.first(where: { $0.name == n }) else { return close() }
            if let p = creek.point, !p.isMouth { return choose(.place(p.name), closer: closer) }   // its own rules come first
            pts = creek.pts.first.map { [$0] } ?? []
        case .area(let i):
            guard scene.areas.indices.contains(i) else { return close() }
            pts = scene.areas[i].pts
            length = zip(pts, pts.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }
        }
        turn += 1
        target = pts.isEmpty ? nil : Target(at: pts[pts.count / 2], closer: closer, length: length, turn: turn)
        aim = target
    }

    func tap(_ p: CGPoint) {
        // Judged by the view the names were placed for, which is the one on the screen once the fingers are still.
        guard let e = placed, let l = layout else { return }
        if let c = RiverChart.hit(scene, e, w, h, l, p.x, p.y) { choose(c) } else if choice != nil || offered != nil { close() } else { offer(p) }
    }

    private func offer(_ p: CGPoint) {
        guard let g = ground(at: p) else { return }
        offered = scene.lonLat(g); turn += 1
        target = Target(at: g, closer: false, length: 0, turn: turn)   // not left under its own card
        aim = target
    }

    /// Brings the chosen place into the open part of the map, beside its card, and closer in when it is only a speck.
    func showTarget() {
        guard let t = target, let e = eye, w > 0 else { return }
        target = nil
        let s = t.closer ? min(Self.closest, max(e.s, 110 / RiverChart.mile, t.length > 0 ? 60 / t.length : 0)) : e.s
        let left = cardAtSide && card.width > 0 ? 12 + card.width : 0, bottom = cardAtSide ? h : h - card.height
        let x = (t.at.x - e.x) * s + w / 2, y = (t.at.y - e.y) * s + h / 2
        if t.closer {
            untouched = false
            let right = w - buttonsW
            return show(clamp(RiverChart.Eye(x: t.at.x - ((left + right) / 2 - w / 2) / s, y: t.at.y - (bottom / 2 - h / 2) / s, s: s)))
        }
        // Only as far as it takes, so that the rest of the river stays on the screen.
        func hold(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v < lo ? lo + 12 : v > hi ? hi - 12 : v }
        var toX = hold(x, left + 30, w - 30), toY = hold(y, 30, bottom - 30)
        if toY < toolsH { toX = min(toX, w - buttonsW - 12) }
        if toY < RiverChart.saveH + 12, toX > saveX - 20, toX < saveX + 172 { toY = RiverChart.saveH + 24 }
        guard toX != x || toY != y else { return }
        show(clamp(RiverChart.Eye(x: e.x + (x - toX) / s, y: e.y + (y - toY) / s, s: s)))
    }
}
