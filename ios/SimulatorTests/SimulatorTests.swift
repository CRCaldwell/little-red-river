import XCTest

/// Runs the real apps (iPhone, Apple TV, Apple Watch) in Apple's simulators and reads what is on the screen. The app is
/// launched on the simulated feeds the unit tests use (never the live feed), with a clock the test sets: see
/// Tailwater/Data/SimulatedFeed.swift. The test clock is December 22, 2026, 5:00 PM Central.
@MainActor
final class SimulatorTests: XCTestCase {
    private struct River { let id, dam, name, watch: String }
    private let rivers = [
        River(id: "greers_ferry", dam: "Greers Ferry", name: "Little Red River", watch: "Little Red"),
        River(id: "bull_shoals", dam: "Bull Shoals", name: "White River", watch: "White River"),
        River(id: "norfork", dam: "Norfork", name: "North Fork River", watch: "Norfork"),
        River(id: "beaver", dam: "Beaver", name: "White River (Beaver tailwater)", watch: "Beaver"),
    ]
    private var greers: River { rivers[0] }
    private var bullShoals: River { rivers[1] }

    private let app = XCUIApplication()
    private var folder = URL(fileURLWithPath: "/")
    private var cases: [String: String] = [:]

    override func setUp() async throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "parity_cases", withExtension: "json"))
        let all = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])["cases"] as? [[String: Any]]
        for c in try XCTUnwrap(all) { cases[c["name"] as! String] = c["feed"] as? String }
        let dams = rivers.map { ["id": $0.id, "name": $0.dam, "river": $0.name] }
        try save(["generated_at": "2026-12-22T22:50:00+00:00", "dams": dams], "index.json")
        for r in rivers { try serve(r, "fresh zero") }
        try clock("2026-12-22T23:00:00Z")
    }

    override func tearDown() async throws {
        app.terminate()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - the simulated server and clock

    /// Saved the way backend/seal.py publishes a file: with the number of its parts, without which it counts as damaged.
    private func save(_ json: [String: Any], _ name: String) throws {
        func size(_ v: Any) -> Int {
            if let o = v as? [String: Any] { return o.reduce(0) { $1.key == "parts" ? $0 : $0 + 1 + size($1.value) } }
            return (v as? [Any])?.reduce(0) { $0 + 1 + size($1) } ?? 0
        }
        var json = json
        json["parts"] = size(json)
        try JSONSerialization.data(withJSONObject: json).write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    /// Puts one of the shared cases on the server as this river's file, with any of its current readings changed.
    private func serve(_ r: River, _ name: String, _ readings: [String: Any] = [:]) throws {
        var f = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(try XCTUnwrap(cases[name], name).utf8)) as? [String: Any])
        f["dam"] = (f["dam"] as? [String: Any] ?? [:]).merging(["id": r.id, "name": r.dam, "river": r.name]) { $1 }
        f["flies"] = [["name": "Test fly"]]
        if !readings.isEmpty { f["current"] = (f["current"] as? [String: Any] ?? [:]).merging(readings) { $1 } }
        try save(f, "\(r.id).json")
    }
    private func fail(_ r: River) throws { try FileManager.default.removeItem(at: folder.appendingPathComponent("\(r.id).json")) }
    private func clock(_ time: String) throws { try Data(time.utf8).write(to: folder.appendingPathComponent("now.txt"), options: .atomic) }

    private func launch() {
        app.terminate()
        app.launchEnvironment["SIMULATED_FEED"] = folder.path
        app.launch()
    }

    // MARK: - reading the screen

    /// Every word in the app's window, top to bottom, with commas and line breaks taken out.
    private func visible() -> String {
        var out: [String] = []
        func walk(_ e: XCUIElementSnapshot) {
            for s in [e.label, e.value as? String ?? ""] where !s.isEmpty && s != out.last { out.append(s) }
            e.children.forEach(walk)
        }
        if let s = try? app.snapshot() { walk(s) }
        return out.joined(separator: " ").replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\n", with: " ")
    }

    /// `whole` = the whole screen: a picture of the app alone is cut off when the phone is on its side.
    private func picture(_ name: String, whole: Bool = false) {
        let a = XCTAttachment(screenshot: whole ? XCUIScreen.main.screenshot() : app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Opens a river's screen (its card, on the iPhone's home screen).
    /// `listed` = what the Watch's own list of rivers must say about it first.
    private func open(_ r: River, listed: String? = nil) {
        #if os(tvOS)
        for _ in 0..<4 where !visible().contains("\(r.dam) Dam") {
            XCUIRemote.shared.press(.right)
            sleep(2)
        }
        XCTAssertTrue(visible().contains("\(r.dam) Dam"), "can't get to \(r.dam): \(visible())")
        #elseif os(watchOS)
        let change = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Change river'")).firstMatch
        for _ in 0..<4 where !change.isHittable { app.swipeDown() }
        XCTAssertTrue(change.waitForExistence(timeout: 30))
        change.tap()
        XCTAssertTrue(app.staticTexts["Rivers"].waitForExistence(timeout: 20), visible())
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label CONTAINS 'Change river'", r.watch)).firstMatch
        for _ in 0..<4 where !choice.isHittable { app.swipeUp() }
        if let listed { XCTAssertTrue(choice.label.contains(listed), "the list says: \(choice.label)") }
        choice.tap()
        sleep(2)
        #else
        let card = self.card(r)
        for _ in 0..<6 where !card.exists || !card.isHittable { app.swipeUp() }
        XCTAssertTrue(card.exists, "no card for \(r.dam)")
        #endif
    }

    #if os(iOS)
    private func card(_ r: River) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(r.dam) Dam")).firstMatch }

    private func refresh() {
        let b = app.buttons.matching(NSPredicate(format: "label IN {'Refresh', 'Arrow Clockwise Circle'} OR identifier == 'arrow.clockwise.circle.fill'")).firstMatch
        for _ in 0..<6 where !b.isHittable { app.swipeDown() }
        b.tap()
    }
    #endif

    /// What the app says about a river: the whole screen on the Apple TV and Watch, the river's own card on the iPhone.
    private func words(_ r: River) -> String {
        #if os(iOS)
        let c = card(r)
        return c.exists ? c.label.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\n", with: " ") : ""
        #elseif os(watchOS)
        var all = visible()
        // Half a screen at a time, so that nothing is scrolled past unread.
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)), high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        for _ in 0..<7 { low.press(forDuration: 0.05, thenDragTo: high); all += " | " + visible() }
        for _ in 0..<4 { app.swipeDown() }
        return all
        #else
        return visible()
        #endif
    }

    /// Reads a river until `has` is all there (the screen may still be loading, or its minute may not be up), then checks
    /// that none of `never` is. "Not generating", "Minimum flow only" and "safe" may never appear.
    private func expect(_ r: River, _ shot: String, within seconds: Double = 40, has: [String], never: [String] = [], line: UInt = #line) {
        let end = Date().addingTimeInterval(seconds)
        func missing(_ t: String) -> [String] { has.filter { h in !h.split(separator: "|").contains { t.localizedCaseInsensitiveContains($0) } } }
        var text = words(r)
        #if os(watchOS)
        // The Watch is read in several glances, and the screen may change between two of them. Then only a second reading counts.
        var waited = false
        while !missing(text).isEmpty && Date() < end { sleep(1); text = words(r); waited = true }
        // It may also change during the very first reading: a word that must not be there has to be there twice.
        if waited || never.contains(where: { n in n.split(separator: "|").contains { text.localizedCaseInsensitiveContains($0) } }) { text = words(r) }
        #else
        while !missing(text).isEmpty && Date() < end { sleep(1); text = words(r) }
        #endif
        picture(shot)
        XCTAssertEqual(missing(text), [], "not on the screen: \(text)", line: line)
        // W-02: the safety warning is on every screen, whatever the reading says. It is the only place that may say "safe".
        let warning = "Generation and river levels can change without notice. This app does not establish that it is safe to enter the river."
        #if os(iOS)
        XCTAssertTrue(visible().contains(warning), "no safety warning: \(visible())", line: line)
        #else
        XCTAssertTrue(text.contains(warning), "no safety warning: \(text)", line: line)
        #endif
        text = text.replacingOccurrences(of: warning, with: "")
        for n in never + ["Not generating", "Minimum flow only", "safe"] {
            for one in n.split(separator: "|") { XCTAssertFalse(text.localizedCaseInsensitiveContains(one), "\"\(one)\" in: \(text)", line: line) }
        }
    }

    /// A total release, as the iPhone and Apple TV say it or as the Watch does.
    private func release(_ cfs: Int) -> String { "Release \(cfs) cfs|\(cfs) cfs release" }

    // MARK: - tests

    /// S-01, S-05 to S-08: a missing reading, a total that isn't known, spillway water, low output, a schedule that was not
    /// rechecked, and a day with only our forecast.
    func testReadings() throws {
        let unknown = "Generation status unknown", none = "No generation observed"
        for (name, has, never) in [
            ("fresh zero", [none, "Observed: 4:00 PM", release(20)], [unknown]),
            ("every reading null", [unknown, "cannot be verified"], [none, "Observed:"]),
            ("turbine 20, spillway null, no total", [none, "Total release unavailable"], [release(20)]),
            ("turbine 20, spillway 2000, no total", ["Water is being released without generation", release(2020), "calculated"], []),
            ("no generation: turbine null, spillway 10000, total null", ["Water is being released", "Total release unavailable"], [release(10000)]),
            ("low output, steady", ["Generating at low output"], [none]),
            ("forecast made 4 hours ago", ["delayed forecast from 1:00 PM"], []),
            ("stale zero", ["Data delayed", "5 hours ago"], [none]),
            ("no schedule or forecast", ["Schedule unavailable|schedule and forecast unavailable"], ["None planned", "No generation scheduled"]),
            ("schedule last checked yesterday", ["schedule not verified|verification unavailable"], []),
            ("20% for the day, no hour likelier", ["schedule unavailable; forecast generation probability 20%"], ["None planned", "likely calm"]),
        ] as [(String, [String], [String])] {
            try serve(greers, name)
            launch()
            expect(greers, name, has: has, never: never)
        }
    }

    /// S-02: Greers Ferry (20 cfs) is on the screen, Bull Shoals fails, and then Bull Shoals arrives with 670 cfs. The app
    /// stays open throughout and loads the new file by itself (iPhone: with its refresh button).
    func testNothingOfThePreviousRiver() throws {
        try fail(bullShoals)
        launch()
        expect(greers, "switch 1, Greers Ferry", has: ["Greers Ferry|Little Red", release(20)])
        open(bullShoals)
        expect(bullShoals, "switch 2, Bull Shoals failed", has: ["Bull Shoals|White River", "Generation status unknown"],
               never: ["Greers Ferry", "Little Red", release(20), "No generation observed", "Observed:"])
        try serve(bullShoals, "fresh zero", ["turbine_cfs": 670, "spill_cfs": 0, "release_cfs": 670, "release_source": "reported"])
        #if os(iOS)
        refresh()
        open(bullShoals)
        #elseif os(watchOS)
        // The Watch loads again when it is raised after five minutes.
        sleep(305)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        #endif
        expect(bullShoals, "switch 3, Bull Shoals loaded", within: 330, has: ["Bull Shoals|White River", release(670)],
               never: ["Greers Ferry", "Little Red", "Generation status unknown", release(20)])
    }

    /// S-03: an open screen, no new data: the reading turns "Data delayed" when it passes three hours.
    func testReadingAgesWhileOpen() throws {
        try clock("2026-12-23T00:59:00Z")
        launch()
        // The lake level has its own time, from the start of that hour, so it is "Data delayed" already. The generation reading is not.
        expect(greers, "open, 2 h 59 min old", has: ["No generation observed"], never: ["3 hours ago", "last readings received"])
        try clock("2026-12-23T01:01:00Z")
        expect(greers, "same screen, 3 h 1 min old", within: 100, has: ["Data delayed", "3 hours ago"], never: ["No generation observed"])
    }

    /// S-04: four rivers at once. One is stale, then missing; the other three keep their own readings.
    func testOneBadRiverOfFour() throws {
        for missing in [false, true] {
            try serve(rivers[2], "fresh, generating")
            try serve(rivers[3], "turbine 20, spillway 2000, no total")
            if missing { try fail(bullShoals) } else { try serve(bullShoals, "stale zero") }
            launch()
            let how = missing ? "missing" : "stale"
            for (r, has, never) in [
                (greers, ["No generation observed", release(20)], ["Data delayed", "status unknown"]),
                (bullShoals, [missing ? "Generation status unknown" : "Data delayed"], ["No generation observed"]),
                (rivers[2], ["Generating", release(6820)], ["Data delayed", "status unknown", "No generation observed"]),
                (rivers[3], ["Water is being released without generation", release(2020)], ["Data delayed", "status unknown"]),
            ] as [(River, [String], [String])] {
                if r.id != greers.id { open(r, listed: r.id == rivers[3].id ? "Water released" : r.id == rivers[2].id ? "Generating" : nil) }
                expect(r, "four rivers, Bull Shoals \(how), \(r.dam)", has: has, never: never)
            }
        }
    }

    #if os(iOS)
    /// A refresh that brings a damaged file (its three flow figures are gone) doesn't take away the warning on the screen.
    func testDamagedRefreshKeepsTheWarning() throws {
        let name = "turbine 20, spillway 2000, no total", said = ["Water is being released without generation", release(2020)]
        try serve(greers, name)
        launch()
        expect(greers, "before a damaged refresh", has: said)
        var f = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("\(greers.id).json"))) as? [String: Any])
        var now = try XCTUnwrap(f["current"] as? [String: Any])
        for k in ["turbine_cfs", "spill_cfs", "release_cfs"] { now[k] = nil }
        f["current"] = now
        try save(f, "\(greers.id).json")
        refresh()
        sleep(5)
        expect(greers, "after a damaged refresh", has: said, never: ["Total release unavailable"])
    }

    /// S-01 on a river's own tabs: hours nobody has reported are named as missing, not left to look like zero.
    func testMissingHoursOnTheTabs() throws {
        try serve(greers, "missing and broken history rows")
        launch()
        open(greers)
        card(greers).tap()
        func tab(_ name: String, has: [String]) {
            let b = app.buttons[name].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 20), name)
            for _ in 0..<5 where !b.isHittable { app.scrollViews.containing(.button, identifier: "Now").firstMatch.swipeLeft() }
            b.tap()
            sleep(2)
            picture("tab, \(name)")
            let text = visible()
            for h in has { XCTAssertTrue(text.contains(h), "\"\(h)\" not on \(name): \(text)") }
        }
        tab("Now", has: ["No generation observed"])
        tab("Schedule", has: ["no metered reading (narrow grey bars). That does not mean zero."])
        tab("Lake", has: ["missing a generation reading (shown grey)", "That does not mean zero."])
    }

    /// The river map under real fingers: a place opens its card, a slide moves the map and not the page, and a spot is saved
    /// with the button, by holding a finger down, and from a tap on open map. A saved spot is still there after the app closes.
    func testRiverMap() throws {
        launch()
        // iOS 27 fails a test that asks whether something off the screen can be tapped, so where it is comes first.
        func inReach(_ e: XCUIElement) -> Bool { e.exists && app.frame.contains(e.frame) && e.isHittable }
        func openMap() -> XCUIElement {
            let r = rivers[2]
            open(r); card(r).tap()
            let tab = app.buttons["Maps"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 20))
            for _ in 0..<6 where !inReach(tab) { app.scrollViews.containing(.button, identifier: "Now").firstMatch.swipeLeft() }
            tab.tap()
            let map = app.descendants(matching: .any)["river map"].firstMatch
            XCTAssertTrue(map.waitForExistence(timeout: 20), visible())
            return map
        }
        // Beside the map, because a finger on it moves the map.
        func scroll(_ from: Double = 0.85, _ to: Double = 0.4) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: from)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: to)))
            sleep(1)
        }
        let names = ["button", "holding", "tap"].map { "By \($0) \(Int.random(in: 1000...9999))" }   // spots outlive a test run
        let map = openMap()
        for _ in 0..<4 where map.frame.maxY > app.frame.maxY - 40 { scroll(0.85, 0.75) }
        func spot(_ x: Double, _ y: Double) -> XCUICoordinate { map.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func has(_ words: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 8) }
        func keep(_ name: String) {
            XCTAssertTrue(has("Save this spot"), visible())
            let field = app.textFields.firstMatch
            field.tap(); field.typeText(name)
            picture("saving \(name)")
            let save = app.buttons["Save"].firstMatch
            XCTAssertTrue(save.isHittable, "Save is out of reach")
            save.tap(); sleep(2)
        }
        picture("map")
        let top = map.frame.minY
        spot(0.4, 0.4).press(forDuration: 0.05, thenDragTo: spot(0.4, 0.7))
        sleep(1)
        XCTAssertEqual(map.frame.minY, top, accuracy: 1, "the page scrolled instead of the map")
        app.buttons["Show the whole river"].tap()
        map.pinch(withScale: 2, velocity: 2); sleep(1); picture("map, after a pinch")
        app.buttons["Show the whole river"].tap()

        app.buttons["save a spot"].tap()
        spot(0.3, 0.75).tap()
        keep(names[0])
        spot(0.3, 0.6).press(forDuration: 1)
        keep(names[1])
        spot(0.7, 0.85).tap()
        XCTAssertTrue(app.buttons["save this spot"].waitForExistence(timeout: 8), visible())
        picture("map, save this spot?")
        app.buttons["save this spot"].tap()
        keep(names[2])

        launch()
        _ = openMap()
        for name in names {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            for _ in 0..<5 where !row.exists { scroll() }
            XCTAssertTrue(row.exists, "\(name) is gone: \(visible())")
        }
        let access = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Quarry Park'")).firstMatch
        for _ in 0..<12 where !inReach(access) { scroll() }
        access.tap(); sleep(2)
        XCTAssertTrue(has("river miles below Norfork Dam"), visible())
        picture("map, a place from the list")

        // A phone on its side has little room above the keyboard: Save must still be there.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", names[0])).firstMatch
        for _ in 0..<12 where !inReach(row) { scroll(0.85, 0.6) }
        row.tap()
        XCTAssertTrue(has("Edit spot"), visible())
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        app.textViews.firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "no keyboard")
        sleep(1)
        picture("edit spot, on its side", whole: true)
        XCTAssertTrue(inReach(app.buttons["Save"].firstMatch), "Save is out of reach: \(app.buttons["Save"].firstMatch.frame) in \(app.frame)")
    }
    #endif
}
