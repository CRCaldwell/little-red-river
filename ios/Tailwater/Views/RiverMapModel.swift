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
    struct Target: Equatable { let at: RiverChart.P, closer: Bool, length: Double, turn: Int }
    private(set) var target: Target?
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
        if !kept { close() }
        if section > new.sections.count { section = 0 }
        if fitted { showHome() } else if let e = eye { show(clamp(e)) }
    }

    func resize(_ new: CGSize) {
        guard new != size, new.width > 0, new.height > 0 else { return }
        size = new
        if let e = eye, !fitted { show(clamp(e)) } else { showHome() }
    }

    private func clamp(_ e: RiverChart.Eye) -> RiverChart.Eye {
        let whole = RiverChart.fit(scene.river, w, h)
        func hold(_ v: Double, _ all: [Double]) -> Double { min(max(v, (all.min() ?? v) - 1500), (all.max() ?? v) + 1500) }
        return RiverChart.Eye(x: hold(e.x, scene.river.map(\.x)), y: hold(e.y, scene.river.map(\.y)), s: min(Self.closest, max(whole.s * 0.8, e.s)))
    }
    private static let closest = 700 / RiverChart.mile

    private func show(_ e: RiverChart.Eye) { eye = e; placed = e; fitted = false }
    func showHome() {
        guard w > 0 else { return }
        let s = section > 0 ? scene.sections[section - 1] : nil
        show(clamp(RiverChart.fit(s.map { RiverChart.stretch(scene, from: $0.from, to: $0.to) } ?? scene.river, w, h)))
        fitted = true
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
        eye = clamp(RiverChart.Eye(x: e.x - dx / e.s, y: e.y - dy / e.s, s: e.s)); fitted = false
    }
    /// Zooms about a point of the screen, which stays where it is.
    func zoom(_ f: Double, about p: CGPoint) {
        guard let e = eye, let g = ground(at: p) else { return }
        let s = clamp(RiverChart.Eye(x: e.x, y: e.y, s: e.s * f)).s
        show(clamp(RiverChart.Eye(x: g.x - (p.x - w / 2) / s, y: g.y - (p.y - h / 2) / s, s: s)))
    }
    func zoom(_ f: Double) { zoom(f, about: CGPoint(x: w / 2, y: h / 2)) }
    /// The fingers have left: the names are placed again.
    func settle() { placed = eye }

    // MARK: - names

    private struct Key: Equatable { let eye: RiverChart.Eye, size: CGSize, choice: RiverChart.Choice?, card: CGSize, day: String, scene: ObjectIdentifier }
    @ObservationIgnored private var names: (key: Key, layout: RiverChart.Layout)?
    var layout: RiverChart.Layout? {
        guard let e = placed, w > 0 else { return nil }
        let key = Key(eye: e, size: size, choice: choice, card: card, day: day, scene: ObjectIdentifier(scene))
        if let n = names, n.key == key { return n.layout }
        // Names stay clear of the buttons, the scale, the hint, the north arrow and the card.
        var clear: [RiverChart.Box] = [
            .init(x0: w - RiverChart.buttonsW, y0: 0, x1: w, y1: min(h, RiverChart.buttonsH)), .init(x0: 0, y0: h - 34, x1: w < 500 ? w : 150, y1: h),
            .init(x0: w - 290, y0: h - 32, x1: w, y1: h), .init(x0: 0, y0: 0, x1: 34, y1: 44), .init(x0: 34, y0: 0, x1: 190, y1: 54),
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

    func close() { choice = nil; target = nil; offered = nil; card = .zero }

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
    }

    /// Brings the chosen place into the open part of the map, beside its card, and closer in when it is only a speck.
    func showTarget() {
        guard let t = target, let e = eye, w > 0 else { return }
        target = nil
        let s = t.closer ? min(Self.closest, max(e.s, 110 / RiverChart.mile, t.length > 0 ? 60 / t.length : 0)) : e.s
        let left = cardAtSide && card.width > 0 ? 12 + card.width : 0, right = w - RiverChart.buttonsW, bottom = cardAtSide ? h : h - card.height
        let x = (t.at.x - e.x) * s + w / 2, y = (t.at.y - e.y) * s + h / 2
        guard t.closer || x < left + 30 || x > right - 30 || y < 30 || y > bottom - 30 else { return }
        show(clamp(RiverChart.Eye(x: t.at.x - ((left + right) / 2 - w / 2) / s, y: t.at.y - (bottom / 2 - h / 2) / s, s: s)))
    }
}
