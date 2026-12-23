import SwiftUI
import Vision
import XCTest
@testable import Tailwater

/// Draws the real screens from the simulated feeds and reads the words back off the picture, so a screen that ignores
/// the shared rules fails even when the rules themselves are right. Pictures are kept in the test results.
@MainActor
final class SafetyScreens: XCTestCase {
    override func tearDown() async throws { Dates.now = { Date() } }

    private func store(_ name: String, minutesLater: Double = 0) throws -> (FeedStore, String) {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == name }, name)
        let now = try XCTUnwrap(Dates.time(c.now)).addingTimeInterval(minutesLater * 60)
        Dates.now = { now }
        let s = FeedStore()
        s.feeds = [:]
        s.feeds[c.id] = try? FeedCheck.parse(Data(c.feed.utf8), id: c.id)
        s.tick()
        return (s, c.id)
    }

    private func words<V: View>(_ view: V, _ store: FeedStore, _ picture: String, width: CGFloat = 390) throws -> String {
        try read(screen(view, store, width: width), picture)
    }

    private func screen<V: View>(_ view: V, _ store: FeedStore, width: CGFloat = 390) -> ImageRenderer<some View> {
        let r = ImageRenderer(content: view.environment(store).frame(width: width).padding(12).background(Theme.bg).environment(\.colorScheme, .dark))
        r.scale = 2
        return r
    }

    /// An open screen redraws a moment after its data changes: reads it again until the new words are there, for up to
    /// 50 tries, and returns the last reading either way.
    private func redrawn<V: View>(_ r: ImageRenderer<V>, _ picture: String, until word: String) async throws -> String {
        var text = try read(r, picture)
        for _ in 0..<50 where !text.localizedCaseInsensitiveContains(word) {
            try await Task.sleep(for: .milliseconds(20))
            text = try read(r, picture)
        }
        return text
    }

    private func read<V: View>(_ r: ImageRenderer<V>, _ picture: String) throws -> String {
        let image = try XCTUnwrap(r.cgImage)
        let shot = XCTAttachment(image: image, name: picture)
        add(shot)
        let read = VNRecognizeTextRequest()
        read.recognitionLevel = .accurate
        read.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([read])
        return (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    private func home(_ name: String, minutesLater: Double = 0) throws -> String {
        let (s, id) = try store(name, minutesLater: minutesLater)
        return try words(RiverCard(id: id, feed: s.feeds[id]), s, "home, \(name), \(Int(minutesLater)) min later")
    }
    private func now(_ name: String) throws -> String {
        let (s, id) = try store(name)
        let f = try XCTUnwrap(s.feeds[id])
        return try words(NowView(feed: f, damId: id), s, "now, \(name)")
    }

    private func expect(_ text: String, has: [String], never: [String] = [], line: UInt = #line) {
        for h in has { XCTAssertTrue(text.localizedCaseInsensitiveContains(h), "missing \"\(h)\" in: \(text)", line: line) }
        for n in never + ["Not generating", "Minimum flow only", "safe"] { XCTAssertFalse(text.localizedCaseInsensitiveContains(n), "\"\(n)\" in: \(text)", line: line) }
    }

    func testMeasuredZero() throws {
        expect(try home("fresh zero"), has: ["No generation observed", "Observed: 4:00 PM", "60 min ago"])
    }

    func testMissingReadingsAreUnknown() throws {
        for name in ["every reading null", "sections missing", "bad types", "generation null, units zero"] {
            expect(try home(name), has: ["Generation status unknown", "cannot be verified"], never: ["No generation observed", "Observed:"])
        }
        expect(try now("every reading null"), has: ["Generation status unknown", "No reading available"], never: ["No generation observed"])
    }

    /// The ID and dam name are right, but the file says it is for another river. Goes through the app's own refresh, with
    /// a simulated server: the file is refused, and the card says so instead of showing any of its readings.
    func testFileNamingAnotherRiverIsRefused() async throws {
        for name in ["wrong river", "right id, wrong name", "right id and name, wrong river"] {
            let (s, id) = try await refreshed(name)
            XCTAssertNil(s.feeds[id], name)
            expect(try words(RiverCard(id: id, feed: s.feeds[id]), s, "home, \(name)"), has: ["Generation status unknown"], never: ["No generation observed", "20 cfs", "455.2"])
        }
        // Control: the same route shows a good file's reading.
        let (s, id) = try await refreshed("fresh zero")
        expect(try words(RiverCard(id: id, feed: s.feeds[id]), s, "home, refreshed"), has: ["No generation observed", "Observed: 4:00 PM"], never: ["Generation status unknown"])
    }

    /// A store after its real refresh of one river, served the named case and nothing else.
    private func refreshed(_ name: String) async throws -> (FeedStore, String) {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == name }, name)
        let now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        let s = FeedStore()
        try await refresh(s, c.id, serving: Data(c.feed.utf8))
        return (s, c.id)
    }

    /// The app's own refresh of one river, with a simulated server that has only this file, or none at all. The saved copy
    /// on this Mac is set aside meanwhile and put back.
    private func refresh(_ s: FeedStore, _ id: String, serving file: Data?) async throws {
        let saved = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed/\(id).json")
        let before = try? Data(contentsOf: saved)
        try? FileManager.default.removeItem(at: saved)
        SimulatedServer.files = file.map { ["\(id).json": $0] } ?? [:]
        SimulatedServer.served = []
        URLProtocol.registerClass(SimulatedServer.self)
        defer {
            URLProtocol.unregisterClass(SimulatedServer.self)
            try? FileManager.default.removeItem(at: saved)
            try? before?.write(to: saved)
        }
        await s.refresh(dam: id)
        XCTAssertEqual(SimulatedServer.served.contains("\(id).json"), file != nil, "the simulated file was never read")
    }

    func testOldReadingIsDelayed() throws {
        expect(try home("stale zero"), has: ["Data delayed", "observed at", "last readings received"], never: ["No generation observed"])
        expect(try now("stale, was generating"), has: ["Data delayed", "last readings received"])
    }

    /// One store and one card, left open across the 3-hour limit with no refresh. Only the app's own clock may change it.
    func testReadingAgesWhileOpen() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" })
        let start = try XCTUnwrap(Dates.time(c.now)), before = start.addingTimeInterval(119 * 60), after = start.addingTimeInterval(121 * 60)
        let minute = AsyncStream<Void>.makeStream()
        Dates.now = { before }
        let s = FeedStore(everyMinute: { for await _ in minute.stream { return } })
        s.feeds = [c.id: try FeedCheck.parse(Data(c.feed.utf8), id: c.id)]
        let card = screen(RiverCard(id: c.id, feed: s.feeds[c.id]), s)
        expect(try read(card, "open card, 119 min later"), has: ["No generation observed"], never: ["Data delayed"])

        Dates.now = { after }
        XCTAssertEqual(s.now, before, "nothing but the clock may move the time")
        minute.continuation.yield()
        for _ in 0..<200 where s.now != after { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(s.now, after, "the clock did not move on by itself")
        expect(try await redrawn(card, "open card, 121 min later", until: "Data delayed"), has: ["Data delayed", "3 hours ago"], never: ["No generation observed"])
        XCTAssertEqual(s.refreshCount, 0)
        XCTAssertTrue(s.attempted.isEmpty, "a refresh ran")
        XCTAssertEqual(FeedStore.clockInterval, .seconds(60))
    }

    /// B2-APL-01: an earlier hour whose "total" only repeats the turbine flow, with no spillway figure, is not a total.
    func testLastTotalIsNeverTheTurbinesAlone() throws {
        for (spill, total, shown) in [("null", "752", nil), ("null", "900", 900), ("0", "752", 752)] as [(String, String, Double?)] {
            let json = #"{"generated_at":"2026-12-22T22:50:00Z","dam":{"id":"greers_ferry","name":"Greers Ferry","river":"Little Red River","units":2,"unit_mw":48,"unit_cfs":3400},"#
                + #""current":{"hour_start":"2026-12-22T21:00:00Z","gen_mwh":0,"units_equiv":0,"turbine_cfs":20,"spill_cfs":null,"release_cfs":null,"release_source":null},"#
                + #""hourly":{"rows":[["2026-12-22T20:00:00Z",10,752,\#(spill),\#(total),455,270],["2026-12-22T21:00:00Z",0,20,null,null,455,270]]}}"#
            let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
            Dates.now = { now }
            let f = try FeedCheck.parse(Data(json.utf8), id: "greers_ferry")
            XCTAssertEqual(f.lastRelease()?.cfs, shown, "spillway \(spill), total \(total)")
            XCTAssertEqual(f.hours.first { $0.genMwh == 10 }?.releaseCfs, shown)
            XCTAssertEqual(f.releaseInfo().parts.contains("Last total: \(total) cfs"), shown != nil)
        }
    }

    func testSpillwayReleaseWithoutGeneration() throws {
        expect(try home("turbine 20, spillway 2000, no total"), has: ["Water is being released without generation", "2,020", "calculated"])
        expect(try home("no generation: turbine null, spillway 10000, total null"), has: ["Water is being released", "Total release unavailable", "10,000"])
    }

    func testTotalIsNeverTheTurbinesAlone() throws {
        expect(try home("turbine 20, spillway null, no total"), has: ["Total release unavailable", "spillway unknown"])
        expect(try now("newest total missing, last total known"), has: ["Total release unavailable", "Last total: 479 cfs"])
    }

    func testLowOutputAndSchedule() throws {
        expect(try home("low output, steady"), has: ["Generating at low output"])
        expect(try home("idle, scheduled to be running now"), has: ["Scheduled to be running now", "No generation in the last hour observed"])
        expect(try home("idle, scheduled later today"), has: ["Generation later today"])
    }

    func testMissingScheduleIsNotNonePlanned() throws {
        expect(try home("no schedule or forecast"), has: ["Schedule unavailable", "forecast unavailable"], never: ["None planned"])
        let (s, id) = try store("no schedule or forecast")
        let f = try XCTUnwrap(s.feeds[id])
        expect(try words(ScheduleView(feed: f, damId: id), s, "schedule, none"), has: ["Schedule unavailable"])
        expect(try words(ForecastView(feed: f, damId: id), s, "forecast, none"), has: ["Forecast unavailable"])
        let (h, hid) = try store("a missing hour in the schedule")
        expect(try words(ScheduleView(feed: try XCTUnwrap(h.feeds[hid]), damId: hid), h, "schedule, hour missing"), has: ["missing from this schedule"])
    }

    /// The watch face is given its whole future at once, so an old reading must turn "OLD" without any new download.
    func testWatchFace() throws {
        let (s, id) = try store("fresh zero")
        let faces = WatchFace.timeline(s.feeds[id], damId: id, now: s.now)
        XCTAssertEqual(faces.first?.word, "NONE")
        XCTAssertEqual(faces.first { $0.status == .delayed }?.date, s.now.addingTimeInterval(2 * 3600 + 1))
        XCTAssertEqual(faces.last?.word, "OLD")
        XCTAssertNil(faces.last?.releaseCfs)
        XCTAssertEqual(WatchFace.timeline(nil, damId: id, now: s.now).map(\.word), ["?"])
        let (m, _) = try store("every reading null")
        XCTAssertTrue(WatchFace.timeline(m.feeds[id], damId: id, now: m.now).allSatisfy { $0.status == .unknown && $0.releaseCfs == nil })
    }

    #if os(macOS)
    /// The Apple TV screen, drawn at TV size by the Mac test.
    private func tv(_ name: String) throws -> String {
        let (s, id) = try store(name)
        UserDefaults.standard.set(id, forKey: "tv.damId")
        return try words(RiverDisplayView().frame(height: 1080), s, "tv, \(name)", width: 1920)
    }

    func testAppleTV() throws {
        expect(try tv("fresh zero"), has: ["No generation observed", "Observed: 4:00 PM"])
        expect(try tv("every reading null"), has: ["Generation status unknown", "cannot be verified"], never: ["No generation observed"])
        expect(try tv("stale zero"), has: ["Data delayed", "last readings received"], never: ["No generation observed"])
        expect(try tv("no generation: turbine null, spillway 10000, total null"), has: ["Water is being released without generation", "Total release unavailable"])
        expect(try tv("no schedule or forecast"), has: ["schedule and forecast unavailable"], never: ["No generation scheduled"])
    }

    /// S-02 on the Apple TV: one open screen. Greers Ferry loads, Bull Shoals fails, the screen moves to Bull Shoals, and
    /// then Bull Shoals arrives.
    func testAppleTVShowsNothingOfThePreviousRiver() async throws {
        let before = UserDefaults.standard.string(forKey: "tv.damId")
        defer { UserDefaults.standard.set(before, forKey: "tv.damId") }
        UserDefaults.standard.set("greers_ferry", forKey: "tv.damId")
        let (s, _) = try await refreshed("fresh zero")
        try await refresh(s, "bull_shoals", serving: nil)
        let tv = screen(RiverDisplayView().frame(height: 1080), s, width: 1920)
        expect(try read(tv, "tv switch 1, Greers Ferry"), has: ["Greers Ferry", "No generation observed", "Release 20"], never: ["Bull Shoals"])

        UserDefaults.standard.set("bull_shoals", forKey: "tv.damId")
        expect(try await redrawn(tv, "tv switch 2, Bull Shoals failed", until: "Bull Shoals"), has: ["Bull Shoals", "White River", "Generation status unknown", "Total release, schedule and forecast unavailable"],
               never: ["Greers Ferry", "Little Red", "Release 20", "No generation observed", "Observed:"])

        let c = try XCTUnwrap(try ParityTests.cases().first { $0.id == "bull_shoals" })
        var f = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(c.feed.utf8)) as? [String: Any])
        var now = try XCTUnwrap(f["current"] as? [String: Any])
        for (k, v) in ["turbine_cfs": 670, "spill_cfs": 0, "release_cfs": 670] { now[k] = v }
        now["release_source"] = "reported"
        f["current"] = now
        try await refresh(s, "bull_shoals", serving: try JSONSerialization.data(withJSONObject: f))
        expect(try await redrawn(tv, "tv switch 3, Bull Shoals loaded", until: "Release 670"), has: ["Bull Shoals", "Release 670"], never: ["Greers Ferry", "Little Red", "Generation status unknown"])
    }
    #endif

    func testWrongRiverIsRefused() throws {
        let (s, id) = try store("wrong river")
        XCTAssertNil(s.feeds[id])
    }
}

private extension XCTAttachment {
    convenience init(image: CGImage, name: String) {
        #if os(macOS)
        self.init(image: NSImage(cgImage: image, size: .zero))
        #else
        self.init(image: UIImage(cgImage: image))
        #endif
        self.name = name
        lifetime = .keepAlways
    }
}

/// Answers every web request of the app: the given files, and "not found" for anything else.
private final class SimulatedServer: URLProtocol {
    nonisolated(unsafe) static var files: [String: Data] = [:]
    nonisolated(unsafe) static var served: Set<String> = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, data = Self.files[url.lastPathComponent]
        if data != nil { Self.served.insert(url.lastPathComponent) }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
