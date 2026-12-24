import SwiftUI
import XCTest
@testable import Tailwater

/// The river map: the same names, symbols, closures and taps as the web map, and what fingers do to it.
@MainActor
final class RiverChartTests: XCTestCase {
    private let rivers = ["greers_ferry", "bull_shoals", "norfork", "beaver", "ouachita", "spring_river"]

    /// The map and its setting as they ship, never a downloaded copy.
    private func file(_ name: String, _ folder: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json", subdirectory: folder) ?? Bundle.main.url(forResource: name, withExtension: "json"), name))
    }
    private func scene(_ id: String, setting: Bool = true, _ change: (inout [String: Any]) -> Void = { _ in }) throws -> RiverChart.Scene {
        var map = try XCTUnwrap(try JSONSerialization.jsonObject(with: file(id, "Rivers")) as? [String: Any])
        change(&map)
        return try XCTUnwrap(RiverMap.chart(JSONSerialization.data(withJSONObject: map), setting: setting ? file("ground_\(id)", "Ground") : nil, id: id))
    }

    private func same(_ a: [String], _ b: [String]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { a, b in
            let x = a.components(separatedBy: "|"), y = b.components(separatedBy: "|")
            return x.count == y.count && zip(x, y).allSatisfy { p, q in p == q || (Double(p).flatMap { v in Double(q).map { abs(v - $0) < 0.2 } } ?? false) }
        }
    }

    /// 98 views worked out by the web map's own code: every symbol, name, road number, closure and tap must be the same.
    func testDrawsWhatTheWebMapDraws() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rivermap_cases", withExtension: "json"))
        let cases = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        XCTAssertGreaterThan(cases.count, 90)
        var scenes: [String: RiverChart.Scene] = [:]
        for c in cases {
            let id = c["id"] as! String, setting = c["setting"] as! Bool, day = c["day"] as! String, key = "\(id) \(setting)"
            let w = (c["W"] as! NSNumber).doubleValue, h = (c["H"] as! NSNumber).doubleValue, v = (c["view"] as! [NSNumber]).map(\.doubleValue)
            let s = try scenes[key] ?? scene(id, setting: setting)
            scenes[key] = s
            let eye = RiverChart.Eye(x: v[0], y: v[1], s: v[2]), title = "\(key) \(c["name"] ?? "") \(w) \(day)"
            let l = RiverChart.layout(s, eye, w, h, chosen: (c["selected"] as? String).map { .place($0) }, keepClear: [.init(x0: w - 54, y0: h - 150, x1: w, y1: h)], day: day) { Double($0.utf16.count) * $1.size * 0.52 }
            var taps: [String] = []
            for x in stride(from: 15.0, to: w, by: 61) {
                for y in stride(from: 15.0, to: h, by: 53) {
                    switch RiverChart.hit(s, eye, w, h, l, x, y) {
                    case .place(let n)?: taps.append("p:" + n)
                    case .creek(let n)?: taps.append("c:" + n)
                    case .area(let i)?: taps.append("a:" + s.areas[i].name)
                    case nil: taps.append("-")
                    }
                }
            }
            func check(_ what: String, _ mine: [String]) { let web = c[what] as! [String]; XCTAssertTrue(same(web, mine), "\(title), \(what): web \(web), here \(mine)") }
            check("areas", l.areas.map(\.name))
            check("markers", l.markers.map { "\($0.kind)|\($0.place?.name ?? "")|\($0.x)|\($0.y)|\($0.r)" })
            check("labels", l.labels.map { "\($0.face.rawValue)|\($0.lines.joined(separator: "/"))|\($0.anchor.rawValue)|\($0.x)|\($0.y)|\($0.leader == nil ? 0 : 1)" })
            check("shields", l.shields.map { "\($0.no)|\($0.x)|\($0.y)" })
            check("towns", l.towns.map(\.name))
            check("taps", taps)
            XCTAssertEqual((c["hidden"] as! NSNumber).intValue, l.hidden, title)
        }
    }

    func testEveryPlaceHasItsMileAndPosition() throws {
        for id in rivers {
            let s = try scene(id)
            XCTAssertFalse(s.places.isEmpty, id)
            for p in s.places { XCTAssertNotNil(p.mile, "\(id): \(p.name)"); XCTAssertEqual(p.coord?.count, 2, "\(id): \(p.name)") }
        }
    }

    /// The White River's winter closure: November 1 through January 31, by the clock on the river.
    func testWinterClosure() throws {
        let s = try scene("bull_shoals")
        func closed(_ day: String) -> Bool { RiverChart.closedNow(s, day).contains { $0.season != nil } }
        XCTAssertEqual(["10-31", "11-01", "12-24", "01-31", "02-01", "07-04"].map(closed), [false, true, true, true, false, false])
        func at(_ t: String) throws -> Date { try XCTUnwrap(ISO8601DateFormatter().date(from: t)) }
        XCTAssertEqual(RiverChart.riverDay(try at("2026-11-01T03:00:00Z")), "10-31")
        XCTAssertEqual(RiverChart.untilMidnight(try at("2027-02-01T05:59:59Z")), 1, accuracy: 0.01)
    }

    /// Dates that can't be read leave the water closed, never open.
    func testUnreadableDatesStayClosed() throws {
        let s = try scene("bull_shoals") { m in
            for k in ["areas", "closures"] {
                m[k] = (m[k] as? [[String: Any]])?.map { a in a["season"] == nil ? a : a.merging(["season": ["soon", 5] as [Any]]) { $1 } }
            }
        }
        XCTAssertTrue(s.areas.contains { $0.kind == "closed" && $0.undated })
        XCTAssertTrue(RiverChart.closedNow(s, "07-04").contains { $0.undated })
    }

    // MARK: - fingers

    private func model(_ id: String = "norfork", _ size: CGSize = CGSize(width: 393, height: 560)) throws -> RiverMapModel {
        let m = RiverMapModel(river: id, scene: try scene(id), day: "12-24")
        m.resize(size)
        return m
    }

    func testTapsOpenPlacesAndOpenMapOffersToSave() throws {
        let m = try model(), marker = try XCTUnwrap(m.layout?.markers.first { $0.place != nil })
        m.tap(CGPoint(x: marker.x, y: marker.y))
        XCTAssertEqual(m.choice, .place(try XCTUnwrap(marker.place?.name)))
        let empty = try XCTUnwrap(stride(from: 60.0, to: 330, by: 10).lazy.flatMap { x in stride(from: 300.0, to: 520, by: 10).map { CGPoint(x: x, y: $0) } }
            .first { p in m.layout.map { RiverChart.hit(m.scene, m.placed!, 393, 560, $0, p.x, p.y) == nil } ?? false })
        m.tap(empty)   // with a card open, a tap beside it only closes it
        XCTAssertNil(m.choice); XCTAssertNil(m.offered)
        m.tap(empty)
        let at = try XCTUnwrap(m.offered), back = try XCTUnwrap(m.screen(at))
        XCTAssertEqual(back.x, empty.x, accuracy: 0.5); XCTAssertEqual(back.y, empty.y, accuracy: 0.5)
        m.placing = true   // the button starts with a clear map
        XCTAssertNil(m.offered)
    }

    func testSlideAndPinch() throws {
        let m = try model(), start = try XCTUnwrap(m.eye), p = CGPoint(x: 120, y: 200), under = try XCTUnwrap(m.ground(at: p))
        m.zoom(2, about: p)
        XCTAssertEqual(try XCTUnwrap(m.eye).s, start.s * 2, accuracy: start.s * 0.01)
        let still = try XCTUnwrap(m.ground(at: p))
        XCTAssertEqual(still.x, under.x, accuracy: 1); XCTAssertEqual(still.y, under.y, accuracy: 1)
        m.slide(30, -20)
        XCTAssertNotEqual(m.eye, m.placed, "the names slide with the map until the finger leaves")
        m.settle()
        XCTAssertEqual(m.eye, m.placed)
        XCTAssertFalse(m.fitted)
        m.choose(section: 0)
        XCTAssertEqual(try XCTUnwrap(m.eye).s, start.s, accuracy: 1e-9)
    }

    /// An iPhone Duo that is opened, or a phone turned on its side, shows the whole river again.
    func testNewSizeFitsAgain() throws {
        let m = try model("bull_shoals")
        XCTAssertFalse(m.cardAtSide)
        m.resize(CGSize(width: 760, height: 600))
        XCTAssertTrue(m.cardAtSide)
        for p in m.scene.river {
            let e = try XCTUnwrap(m.eye)
            let x: Double = (p.x - e.x) * e.s + 380, y: Double = (p.y - e.y) * e.s + 300
            XCTAssertTrue((0...760).contains(x) && (0...600).contains(y))
        }
    }

    // MARK: - pictures, kept with the test results

    func testPictures() throws {
        for id in rivers {
            for (ink, tone) in [(Ink.paper, "paper"), (Ink.slate, "slate")] {
                let m = try model(id)
                try picture(RiverMapDrawing(model: m, ink: ink).frame(width: 393, height: 560), "\(id), \(tone)")
                if tone == "paper", let p = m.scene.places.first(where: { !$0.isMouth }) {
                    m.choose(.place(p.name), closer: true); m.showTarget()
                    try picture(RiverMapDrawing(model: m, ink: ink).frame(width: 393, height: 560), "\(id), close up")
                }
            }
            try picture(RiverMapPicture(ground: RiverGround(scene(id)), scale: 2, ink: .slate, day: "12-24").frame(width: 1420, height: 1080), "\(id), Apple TV", scale: 1)
        }
    }
    private func picture<V: View>(_ v: V, _ name: String, scale: CGFloat = 2) throws {
        let r = ImageRenderer(content: v)
        r.scale = scale
        let image = try XCTUnwrap(r.cgImage, name)
        let a = XCTAttachment(image: image, name: name)
        a.lifetime = .keepAlways
        add(a)
        // A drawing that failed is one flat colour.
        var px = [UInt8](repeating: 0, count: 64 * 64 * 4)
        let c = try XCTUnwrap(CGContext(data: &px, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        var colours = Set<[UInt8]>()
        for i in stride(from: 0, to: px.count, by: 4) { colours.insert(Array(px[i..<(i + 3)])) }
        XCTAssertGreaterThan(colours.count, 12, name)
    }
}
