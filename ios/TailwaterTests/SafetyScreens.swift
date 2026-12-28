import SwiftUI
import Vision
import XCTest
@testable import Tailwater

/// Draws the real screens from the simulated feeds and reads the words back off the picture, so a screen that ignores
/// the shared rules fails even when the rules themselves are right. Pictures are kept in the test results.
@MainActor
final class SafetyScreens: XCTestCase {
    override func tearDown() async throws { Dates.now = { Date() } }

    /// A store that saves in a new folder of its own. The app these tests run in downloads the real feed into the usual one meanwhile.
    private func ownStore() -> FeedStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return FeedStore(cacheDir: folder)
    }

    private func store(_ name: String, minutesLater: Double = 0) throws -> (FeedStore, String) {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == name }, name)
        let now = try XCTUnwrap(Dates.time(c.now)).addingTimeInterval(minutesLater * 60)
        Dates.now = { now }
        let s = ownStore()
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
        // The text reader can skip part of a picture as large as a TV screen, so that one is also read in overlapping quarters.
        // It garbles small words in a very tall one, so that is also read in overlapping thirds.
        let w = Double(image.width), h = Double(image.height)
        var parts: [CGImage] = [image]
        if w > 2000 {
            let corners: [(Double, Double)] = [(0, 0), (0.4, 0), (0, 0.4), (0.4, 0.4)]
            for (x, y) in corners { parts.append(try XCTUnwrap(image.cropping(to: CGRect(x: w * x, y: h * y, width: w * 0.6, height: h * 0.6)))) }
        }
        if h > 3000 {
            for y in [0, 0.3, 0.6] { parts.append(try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: h * y, width: w, height: h * 0.4)))) }
        }
        return try parts.map { (part: CGImage) -> String in
            let read = VNRecognizeTextRequest()
            read.recognitionLevel = .accurate
            read.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: part).perform([read])
            return (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        }.joined(separator: " ")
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
        // The text reader sometimes loses a space ("Dec 21,5:00PM"), reads "·" as "•", or takes a coloured dot for one, so neither
        // spaces nor dots count here.
        func bare(_ s: String) -> String { s.filter { !" ·•●∙".contains($0) } }
        let solid = bare(text)
        for h in has { XCTAssertTrue(solid.localizedCaseInsensitiveContains(bare(h)), "missing \"\(h)\" in: \(text)", line: line) }
        let text = text.replacingOccurrences(of: "safe to enter the river", with: "", options: .caseInsensitive) // the safety warning itself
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
        let s = ownStore()
        try await refresh(s, c.id, serving: Data(c.feed.utf8))
        return (s, c.id)
    }

    /// The app's own refresh of one river, with a simulated server that has only this file, or none at all, and
    /// nothing saved from an earlier refresh.
    private func refresh(_ s: FeedStore, _ id: String, serving file: Data?) async throws {
        try? FileManager.default.removeItem(at: s.cacheDir.appendingPathComponent("\(id).json"))
        SimulatedServer.files = file.map { ["\(id).json": $0] } ?? [:]
        SimulatedServer.served = []
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self) }
        await s.refresh(dam: id)
        XCTAssertEqual(SimulatedServer.served.contains("\(id).json"), file != nil, "the simulated file was never read")
    }

    /// The list of rivers came, but not one river's file: that is no update, so nothing may say "checked just now".
    func testRefreshWithoutAnyRiverIsAFailure() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" }), now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        let list = try seal(["generated_at": "2026-12-22T22:50:00+00:00", "dams": FeedCheck.identity.map { ["id": $0.key, "name": $0.value["name"] ?? "", "river": $0.value["river"] ?? ""] }])
        let s = ownStore()
        SimulatedServer.files = ["index.json": list]
        await s.refreshAll()
        XCTAssertNotNil(s.index)
        XCTAssertNil(s.lastRefresh)
        guard case .failed = s.state else { return XCTFail("\(s.state)") }
        SimulatedServer.files = ["index.json": list, "\(c.id).json": Data(c.feed.utf8)]
        await s.refreshAll()
        XCTAssertNotNil(s.lastRefresh)
        XCTAssertEqual(s.state, .loaded)
    }

    /// The newest radar picture is only "Latest" while it still shows the present.
    func testRadarSaysHowOldItIs() {
        let now = Date()
        func age(_ minutes: Double, newest: Bool = true) -> String { RadarModel.age(now.addingTimeInterval(-minutes * 60), newest: newest, now: now) }
        XCTAssertEqual([age(4), age(30), age(31), age(119), age(185)], ["Latest", "Latest", "31 min old", "119 min old", "3 h old"])
        XCTAssertEqual([age(20, newest: false), age(130, newest: false)], ["20 min ago", "2 h ago"])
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
        // The lake level carries its own time: it was measured at 3 PM, when the hour of the reading began, so it is late already.
        expect(try read(card, "open card, 119 min later"), has: ["No generation observed", "measured 3:00 PM"], never: ["last readings received"])

        Dates.now = { after }
        XCTAssertEqual(s.now, before, "nothing but the clock may move the time")
        minute.continuation.yield()
        for _ in 0..<200 where s.now != after { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(s.now, after, "the clock did not move on by itself")
        expect(try await redrawn(card, "open card, 121 min later", until: "last readings received"), has: ["Data delayed", "3 hours ago", "last readings received"], never: ["No generation observed"])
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

    /// The same when the hour arrives as two rows that each hold half of it, in either order. A spillway figure in either
    /// row makes the total a real one.
    func testLastTotalAcrossTwoRowsOfOneHour() throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
        Dates.now = { now }
        for (spill, shown) in [("null", nil), ("0", 752)] as [(String, Double?)] {
            let a = #"["2026-12-22T20:00:00Z",10,752,null,null,455,270]"#, b = #"["2026-12-22T20:00:00Z",null,null,\#(spill),752,455,270]"#
            for rows in [[a, b], [b, a]] {
                let json = #"{"generated_at":"2026-12-22T22:50:00Z","dam":{"id":"greers_ferry","name":"Greers Ferry","river":"Little Red River","units":2,"unit_mw":48,"unit_cfs":3400},"#
                    + #""current":{"hour_start":"2026-12-22T21:00:00Z","gen_mwh":0,"units_equiv":0,"turbine_cfs":20,"spill_cfs":null,"release_cfs":null,"release_source":null},"#
                    + #""hourly":{"rows":[\#(rows.joined(separator: ",")),["2026-12-22T21:00:00Z",0,20,null,null,455,270]]}}"#
                let f = try FeedCheck.parse(Data(json.utf8), id: "greers_ferry")
                XCTAssertEqual(f.lastRelease()?.cfs, shown, "spillway \(spill)")
                let hour = try XCTUnwrap(f.hours.first { $0.genMwh == 10 })
                XCTAssertEqual(hour.releaseCfs, shown)
                XCTAssertEqual(f.releaseInfo().parts.contains("Last total: 752 cfs"), shown != nil)
            }
        }
    }

    /// Where two pictures of the same size differ over at least `height` of theirs, as parts of the width from 0 to 1. Nil
    /// when they don't.
    private func changed<A: View, B: View>(_ a: A, _ b: B, _ s: FeedStore, _ picture: String, width: CGFloat = 390, height: Double = 1.0 / 3) throws -> ClosedRange<Double>? {
        func pixels(_ r: ImageRenderer<some View>, _ name: String) throws -> (w: Int, h: Int, px: [UInt8]) {
            let image = try XCTUnwrap(r.cgImage)
            add(XCTAttachment(image: image, name: name))
            var px = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let c = try XCTUnwrap(CGContext(data: &px, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return (image.width, image.height, px)
        }
        let p = try pixels(screen(a, s, width: width), picture + ", all measured"), q = try pixels(screen(b, s, width: width), picture + ", some missing")
        XCTAssertEqual([p.w, p.h], [q.w, q.h])
        let columns = (0..<p.w).filter { x in
            (0..<p.h).filter { y in (0..<3).contains { abs(Int(p.px[(y * p.w + x) * 4 + $0]) - Int(q.px[(y * p.w + x) * 4 + $0])) > 12 } }.count > Int(height * Double(p.h))
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return Double(first) / Double(p.w)...Double(last) / Double(p.w)
    }

    /// B2-APL-04: in the Schedule chart, an hour nobody reported is a grey block and a measured zero is not.
    func testScheduleChartTellsMissingFromZero() throws {
        let (s, _) = try store("fresh zero")
        // Hours 6 to 11 go missing, between a measured zero at 5 and a run at 12.
        let mw = (0..<24).map { $0 == 12 ? 96 : 0 } as [Double?]
        var actual = mw, scheduled = mw
        func chart(_ m: [Double?], _ a: [Double?], over: Int = 24) -> some View {
            ScheduleChart(bars: ScheduleView.bars(mw: m, actual: a, over: over), nowHour: nil).frame(height: 240)
        }
        for h in 6..<12 { actual[h] = nil }
        let metered = try XCTUnwrap(try changed(chart(mw, mw), chart(mw, actual), s, "schedule chart, metered"), "missing hours look like zero")
        XCTAssertGreaterThan(metered.lowerBound, 0.2)
        XCTAssertLessThan(metered.upperBound, 0.6)
        for h in 6..<12 { scheduled[h] = nil }
        XCTAssertNotNil(try changed(chart(mw, mw), chart(scheduled, mw), s, "schedule chart, scheduled"), "missing schedule hours look like zero")
        // The grey mark is solid and shows over a run scheduled for the same hour.
        let run = (0..<24).map { (6..<9).contains($0) ? 96 : 0 } as [Double?]
        var unread = run
        for h in 6..<9 { unread[h] = nil }
        let over = try XCTUnwrap(try changed(chart(run, unread, over: 6), chart(run, unread), s, "schedule chart, missing over a run"), "the orange bar hides the missing mark")
        XCTAssertGreaterThan(over.lowerBound, 0.2)
        XCTAssertLessThan(over.upperBound, 0.5)
        XCTAssertEqual(RiverPalette.missing.resolve(in: EnvironmentValues()).opacity, 1)
        // An hour that hasn't ended is not missing.
        let early = ScheduleView.bars(mw: mw, actual: Array(repeating: nil, count: 24), over: 3).filter { $0.series == "Missing" }
        XCTAssertEqual(early.map(\.id), ["a0", "a1", "a2"])
        XCTAssertEqual(ScheduleView.bars(mw: mw, actual: mw, over: 24).filter { $0.v == nil }.count, 0)
    }

    /// B2-APL-04: the same for the Lake tab's generation chart, which also says which hours are missing.
    func testLakeChartTellsMissingFromZero() throws {
        let (s, _) = try store("fresh zero")
        let start = try XCTUnwrap(Dates.time("2026-12-20T06:00:00Z")) // midnight Central
        func points(missing: Range<Int>, absent: Bool = false) -> [LakePoint] {
            (0..<48).filter { !absent || !missing.contains($0) }.map { h in
                LakePoint(date: start.addingTimeInterval(Double(h) * 3600), lakeFt: 455, genMwh: missing.contains(h) ? nil : h == 24 ? 96 : 0)
            }
        }
        func chart(_ p: [LakePoint]) -> some View { GenHistoryChart(points: p, gaps: LakeGap.find(p, hourly: true), hourly: true).frame(height: 160) }
        let all = points(missing: 0..<0)
        XCTAssertTrue(LakeGap.find(all, hourly: true).isEmpty)
        for absent in [false, true] {
            let some = points(missing: 12..<24, absent: absent)
            let grey = try XCTUnwrap(try changed(chart(all), chart(some), s, "lake chart, absent \(absent)"), "missing hours look like zero")
            XCTAssertGreaterThan(grey.lowerBound, 0.15)
            XCTAssertLessThan(grey.upperBound, 0.6)
            XCTAssertEqual(LakeGap.text(LakeGap.find(some, hourly: true), hourly: true),
                           "12 hours are missing a generation reading (shown grey): Dec 20 noon to Dec 21 12am. That does not mean zero.")
        }
        let days = ["2026-12-18", "2026-12-19", "2026-12-22"].compactMap { Dates.day.date(from: $0) }.enumerated().map { LakePoint(date: $1, lakeFt: 455, genMwh: $0 == 1 ? nil : 0) }
        XCTAssertEqual(LakeGap.text(LakeGap.find(days, hourly: false), hourly: false),
                       "3 days are missing a generation reading (shown grey): Dec 19 to Dec 21. That does not mean zero.")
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

    /// The watch face is given its whole future at once, so an old reading must say its age without any new download.
    func testWatchFace() throws {
        let (s, id) = try store("fresh zero")
        let faces = WatchFace.timeline(s.feeds[id], damId: id, now: s.now)
        XCTAssertEqual(faces.first?.word, "NONE")
        XCTAssertEqual(faces.first { $0.status == .delayed }?.date, s.now.addingTimeInterval(2 * 3600 + 1))
        XCTAssertEqual(faces.first { $0.status == .delayed }?.line, "Delayed · 3h old")
        XCTAssertEqual(faces.last?.word, "24h old")
        XCTAssertNil(faces.last?.releaseCfs)
        XCTAssertEqual(WatchFace.timeline(nil, damId: id, now: s.now).map(\.word), ["?"])
        // Water released without generation is never just "None observed", on the face or in the Watch's list of rivers.
        let (w, _) = try store("turbine 20, spillway 2000, no total")
        XCTAssertEqual(WatchFace(date: w.now, feed: try XCTUnwrap(w.feeds[id])).line, "Water released")
        XCTAssertEqual(w.feeds[id]?.genStatus(now: w.now).short, "Water released")
        let (m, _) = try store("every reading null")
        XCTAssertTrue(WatchFace.timeline(m.feeds[id], damId: id, now: m.now).allSatisfy { $0.status == .unknown && $0.releaseCfs == nil && $0.line == "Unavailable" })
    }

    /// A file with a missing or broken part is never saved over a good one (as on Android, B4-AND-01). Here water is being released
    /// without generation, and the file that would hide it has lost its flow figures.
    func testOnlyAWholeFileReplacesTheSavedOne() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "turbine 20, spillway 2000, no total" }), now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        defer { Dates.now = { Date() } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func status(_ answer: String) async -> GenStatus? { await WatchFace.feed(c.id, folder: folder) { Data(answer.utf8) }?.genStatus() }
        let good = await status(c.feed)
        XCTAssertEqual(good, .release)
        for part in ["turbine_cfs", "current", "schedule", "forecast", "hourly", "generated_at"] {
            let bad = c.feed.replacingOccurrences(of: "\"\(part)\":", with: "\"lost\":")
            XCTAssertNotEqual(bad, c.feed)
            XCTAssertFalse(FeedWhole.check("\(c.id).json", Data(bad.utf8)), part)
            let kept = await status(bad)
            XCTAssertEqual(kept, .release, part)
        }
        XCTAssertFalse(FeedWhole.check("index.json", Data(#"{"dams":[{"id":"greers_ferry"}]}"#.utf8)))
        XCTAssertFalse(FeedWhole.check("gauges/07359002.json", Data("{}".utf8)))
        let gauge = seal(#"{"site":"07359002","generated_at":"2026-12-22T22:50:00+00:00","series":{"00060":[[1766440800,310]]}}"#)
        XCTAssertTrue(FeedWhole.check("gauges/07359002.json", Data(gauge.utf8)))
        for bad in [("310", "null"), ("310", "\"x\""), ("[[1766440800,310]]", "[]"), ("series", "lost"), ("07359002", "07076000")] {
            XCTAssertFalse(FeedWhole.check("gauges/07359002.json", Data(gauge.replacingOccurrences(of: bad.0, with: bad.1).utf8)), bad.1)
        }
    }

    /// A server in between can hand out an older copy; it never replaces a newer one. A saved time in the future holds nothing back.
    func testAnOlderFileDoesNotReplaceANewerOne() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" }), now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        defer { Dates.now = { Date() } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func made(_ t: String) -> String { c.feed.replacingOccurrences(of: "2026-12-22T22:50:00+00:00\",\"dam\"", with: "\(t)\",\"dam\"") }
        func shown(_ answer: String) async -> String? { await WatchFace.feed(c.id, folder: folder) { Data(answer.utf8) }?.generatedAt }
        for (answer, want) in [("2026-12-22T22:50:00+00:00", "2026-12-22T22:50:00+00:00"), ("2026-12-22T22:20:00+00:00", "2026-12-22T22:50:00+00:00"),
                               ("2027-12-22T22:20:00+00:00", "2027-12-22T22:20:00+00:00"), ("2026-12-22T22:55:00+00:00", "2026-12-22T22:55:00+00:00")] {
            let got = await shown(made(answer))
            XCTAssertEqual(got, want, answer)
        }
    }

    /// Answers can overlap: the app and a refresh, or two watch faces, ask for the same file at once. Whatever finishes last, the
    /// newest one stays saved, and the one that comes too late gets it.
    func testOverlappingAnswersLeaveTheNewest() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" }), now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("greers_ferry.json")
        func made(_ minute: Int) -> Data { Data(c.feed.replacingOccurrences(of: "2026-12-22T22:50:00+00:00\",\"dam\"", with: String(format: "2026-12-22T22:%02d:00+00:00\",\"dam\"", minute)).utf8) }
        let answers = (0..<48).map(made)
        XCTAssertEqual(Set(answers).count, 48)
        for round in 0..<6 {
            try? FileManager.default.removeItem(at: file)
            let order = (0..<48).shuffled()
            DispatchQueue.concurrentPerform(iterations: 48) { i in _ = FeedWhole.save("greers_ferry.json", answers[order[i]], to: file) }
            XCTAssertEqual(try Data(contentsOf: file), answers[47], "round \(round)")
        }
        XCTAssertEqual(FeedWhole.save("greers_ferry.json", answers[40], to: file), answers[47])
    }

    /// The same for what the screens keep in memory for a few minutes.
    func testAnEarlierAnswerDoesNotReplaceALaterOneInMemory() throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
        Dates.now = { now }
        let held = NewestAnswer<String>()
        var saved: [String] = []
        func keep(_ v: String, _ minutes: Double) -> String { held.keep("k", v, made: now.addingTimeInterval(minutes * 60)) { saved.append(v) } }
        XCTAssertEqual(keep("4:50", -10), "4:50")
        XCTAssertEqual(keep("4:40", -20), "4:50")
        XCTAssertEqual(held.recent("k", 300), "4:50")
        XCTAssertEqual(keep("4:55", -5), "4:55")
        XCTAssertEqual(keep("next week", 7 * 1440), "next week")
        XCTAssertEqual(keep("5:00", 0), "5:00", "a time in the future comes from a wrong clock and holds nothing back")
        XCTAssertEqual(saved, ["4:50", "4:55", "next week", "5:00"])
        Dates.now = { now.addingTimeInterval(301) }
        XCTAssertNil(held.recent("k", 300))
    }

    /// On the screens too: an older file, or one whose reading is behind what came straight from the Corps, takes nothing back.
    func testAnOlderFeedTakesNothingBack() async throws {
        let (s, id) = try store("fresh zero"), c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" })
        let file = s.cacheDir.appendingPathComponent("\(id).json")
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        func refresh(_ minute: String) async -> String? {
            SimulatedServer.files = ["\(id).json": Data(c.feed.replacingOccurrences(of: "2026-12-22T22:50:00+00:00\",\"dam\"", with: "2026-12-22T22:\(minute):00+00:00\",\"dam\"").utf8)]
            await s.refresh(dam: id)
            return s.feeds[id]?.generatedAt
        }
        for (minute, want) in [("52", "52"), ("40", "52"), ("54", "54")] {
            let got = await refresh(minute)
            XCTAssertEqual(got, "2026-12-22T22:\(want):00+00:00")
        }
        try? FileManager.default.removeItem(at: file) // as when it could not be saved
        let kept = await refresh("40")
        XCTAssertEqual(kept, "2026-12-22T22:54:00+00:00")
        var live = try XCTUnwrap(s.feeds[id]).current
        live = Current(hourStart: "2026-12-22T22:00:00+00:00", genMwh: 50, unitsEquiv: 1, turbineCfs: 3000, spillCfs: 0, releaseCfs: 3000, lastLake: live.lastLake, lakeAt: live.lakeAt,
                       lastTailwater: live.lastTailwater, tailwaterAt: live.tailwaterAt, lastLakeVsFull: live.lastLakeVsFull, liveFromCorps: true)
        s.feeds[id] = CorpsLive.merged(try XCTUnwrap(s.feeds[id]), live: live)
        let newer = await refresh("56")
        XCTAssertEqual(newer, "2026-12-22T22:56:00+00:00")
        XCTAssertEqual(s.feeds[id]?.current.genMwh, 50)
        XCTAssertEqual(s.feeds[id]?.genStatus(now: s.now), .on)
    }

    /// Gauge files take their own way into the app. An older one, even one made only minutes earlier, never replaces newer readings.
    func testAnOlderGaugeFileDoesNotReplaceNewerReadings() async throws {
        let site = "07359002", now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
        Dates.now = { now }
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed/gauges/\(site).json")
        try? FileManager.default.removeItem(at: file)
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:]; try? FileManager.default.removeItem(at: file) }
        func flow(_ made: String, _ cfs: Int, gone: String = "") async -> Double? {
            let at = Int(Dates.time(made)!.timeIntervalSince1970) - 600
            let text = seal(#"{"site":"\#(site)","generated_at":"\#(made)","series":{"00060":[[\#(at),\#(cfs)]]}}"#)
            SimulatedServer.files = ["\(site).json": Data(text.replacingOccurrences(of: gone.isEmpty ? "?" : "\"\(gone)\"", with: "\"lost\"").utf8)]
            return await USGSClient.fromFeed(sites: [site], period: "P2D", params: "00060")?.0.first?.latest?.1
        }
        var got: [Double?] = [await flow("2026-12-22T22:50:00Z", 9000)]
        got.append(await flow("2026-12-22T22:20:00Z", 300)) // 40 minutes old: within the 75 minutes, but older than the saved one
        got.append(await flow("2026-12-22T22:55:00Z", 9500))
        got.append(await flow("2026-12-22T22:58:00Z", 300, gone: "generated_at")) // damaged: the caller asks USGS itself
        got.append(await flow("2026-12-22T21:40:00Z", 300))
        XCTAssertEqual(got, [9000, 9000, 9500, nil, 9500])
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("9500"))
        // Nothing newer than 75 minutes: USGS is asked directly.
        try? FileManager.default.removeItem(at: file)
        let old = await flow("2026-12-22T21:40:00Z", 300)
        XCTAssertNil(old)
    }

    /// A supporting file that lost a part its screen needs, or the time it was published, is not saved, and neither is a kind of
    /// file the app doesn't know.
    func testStrippedSupportingFilesAreNotWhole() throws {
        func whole(_ path: String, _ text: String) -> Bool { FeedWhole.check(path, Data(seal(text).utf8)) }
        let good = [("local/norfork.json", #""river":"norfork","emergency":{"call_first":"911"},"safety":{"tips":["Watch the water"]}"#),
                    ("fishing/norfork.json", #""dam":{"id":"norfork"},"regulations":{"summary":"Rules","sections":[{"name":"Trout","rules":["Five a day"]}]}"#),
                    ("guides/norfork.json", #""dam_id":"norfork","entries":[{"name":"A guide"}]"#),
                    ("weather/norfork.json", #""river":"norfork","station":null,"observation":null,"hourly":[{"startTime":"2026-12-22T17:00:00-06:00","temperature":50,"shortForecast":"Clear"}],"daily":[{"startTime":"2026-12-22T18:00:00-06:00","temperature":40,"shortForecast":"Clear"}]"#),
                    ("swpa.json", #""pages":{"2026-12-22":{"NFD":[\#([String](repeating: "0", count: 23).joined(separator: ",")),null]}}"#),
                    ("norfork_history.json", #""dam":"norfork","rows":[["2026-12-21",553.0,null]]"#)]
        for (path, parts) in good {
            XCTAssertTrue(whole(path, "{\(parts),\"generated_at\":\"2026-12-22T22:50:00+00:00\"}"), path)
            XCTAssertFalse(whole(path, "{\(parts)}"), path)
            XCTAssertFalse(FeedWhole.check(path, Data("{\(parts),\"generated_at\":\"2026-12-22T22:50:00+00:00\"}".utf8)), "\(path) without its number of parts")
            for bad in ["", "yesterday", "2026-12-22T22:50:00"] { XCTAssertFalse(whole(path, "{\(parts),\"generated_at\":\"\(bad)\"}"), "\(path) \(bad)") }
        }
        let time = #","generated_at":"2026-12-22T22:50:00+00:00"}"#
        let zeros = [String](repeating: "0", count: 24).joined(separator: ","), pump = [String](repeating: "-10", count: 24).joined(separator: ",")
        XCTAssertTrue(whole("swpa.json", #"{"pages":{"2026-12-22":{"NFD":[\#(zeros)],"HST":[\#(pump)]}}"# + time)) // a pump-back dam elsewhere uses power
        XCTAssertFalse(whole("swpa.json", #"{"pages":{"2026-12-22":{"NFD":[\#(pump)],"HST":[\#(zeros)]}}"# + time))
        for (path, parts) in [("local/norfork.json", #""river":"norfork","emergency":{},"safety":{"tips":["Watch"]}"#), ("local/norfork.json", #""river":"norfork","emergency":{"call_first":"911"},"safety":{"tips":[]}"#),
                              ("guides/norfork.json", #""dam_id":"beaver","entries":[{"name":"A guide"}]"#), ("maps/norfork.json", #""id":"norfork","river":"North Fork River""#),
                              ("weather/norfork.json", good[3].1.replacingOccurrences(of: "norfork", with: "beaver")), ("weather/norfork.json", good[3].1.replacingOccurrences(of: #""river":"norfork","#, with: "")),
                              ("swpa.json", #""pages":{"2026-12-22":{"NFD":[0,0]}}"#), ("swpa.json", #""pages":{"2026-12-22":{}}"#),
                              ("norfork_history.json", #""dam":"norfork","rows":[["yesterday",553.0,null]]"#), ("unknown/norfork.json", #""id":"norfork""#)] {
            XCTAssertFalse(whole(path, "{" + parts + time), parts)
        }
        for sections in ["[]", "[{}]", #"[{"name":"Trout"}]"#, #"[{"name":"Trout","rules":[]}]"#, #"[{"rules":["Five a day"]}]"#, #"[{"name":"Trout","rules":[" "]}]"#] {
            let rules = #"{"summary":"Rules","sections":\#(sections)}"#
            XCTAssertFalse(whole("fishing/norfork.json", #"{"dam":{"id":"norfork"},"regulations":\#(rules)"# + time), sections)
            XCTAssertFalse(try JSONDecoder().decode(Regulations.self, from: Data(seal(rules).utf8)).whole, sections)
        }
    }

    /// A map that lost its closed water would show it as open: it is not saved, and one saved by an earlier version isn't shown.
    func testAMapWithoutItsClosedWaterIsRefused() throws {
        let file = RiverMap.downloadedURL("bull_shoals"), had = try? Data(contentsOf: file)
        defer { try? FileManager.default.removeItem(at: file); if let had { try? had.write(to: file) } }
        try? FileManager.default.removeItem(at: file)
        let bundled = try XCTUnwrap(Bundle.main.url(forResource: "bull_shoals", withExtension: "json", subdirectory: "Rivers") ?? Bundle.main.url(forResource: "bull_shoals", withExtension: "json"))
        var map = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: bundled)) as? [String: Any])
        let area: [String: Any] = ["name": "Closed", "kind": "closed", "fromMile": 0, "toMile": 0.06, "line": [[-92.57, 36.36], [-92.571, 36.361]]]
        map["areas"] = [area]; map["closures"] = [area]; map["generated_at"] = "2026-12-22T22:50:00+00:00"; map["lakeOutline"] = map["lakeOutline"] ?? map["lake"]
        func data(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> Data { var m = map; change(&m); return try seal(m) }
        let good = try data()
        XCTAssertTrue(FeedWhole.check("maps/bull_shoals.json", good))
        RiverMap.storeDownloaded(good, id: "bull_shoals")
        XCTAssertEqual(try Data(contentsOf: file), good)
        for key in ["areas", "closures", "generated_at"] {
            for value in [nil, NSNull(), [Any](), [[String: Any]()], [area.filter { $0.key != "line" }], [area.filter { $0.key != "toMile" }]] as [Any?] {
                let bad = try data { $0[key] = value }
                XCTAssertFalse(FeedWhole.check("maps/bull_shoals.json", bad), "\(key) \(String(describing: value))")
                RiverMap.storeDownloaded(bad, id: "bull_shoals")
                XCTAssertEqual(try Data(contentsOf: file), good)
            }
        }
        RiverMap.storeDownloaded(try data { $0["generated_at"] = "2026-12-22T22:20:00+00:00" }, id: "bull_shoals")
        XCTAssertEqual(try Data(contentsOf: file), good, "an older map")
        XCTAssertFalse(FeedWhole.complete("maps/bull_shoals.json", try data { $0["closures"] = nil }))
        // The collector says how many parts it wrote, so losing one of two closures shows, and so does losing that number.
        let two = try JSONSerialization.jsonObject(with: data { $0["closures"] = [area, area] }) as! [String: Any]
        for closures in [[area], [area, area]] {
            var m = two
            m["closures"] = closures
            XCTAssertEqual(FeedWhole.check("maps/bull_shoals.json", try JSONSerialization.data(withJSONObject: m)), closures.count == 2)
            m["parts"] = nil
            XCTAssertFalse(FeedWhole.check("maps/bull_shoals.json", try JSONSerialization.data(withJSONObject: m)))
        }
        // A river without closed water says so with an empty list.
        func other(_ closures: Any?) throws -> Bool { FeedWhole.check("maps/ouachita.json", try data { $0["id"] = "ouachita"; $0["closures"] = closures }) }
        XCTAssertTrue(try other([Any]()))
        XCTAssertFalse(try other(nil))
    }

    /// Rules with a part missing could read as all there is, so they are not shown.
    func testIncompleteRulesAreNotShown() throws {
        let s = FeedStore()
        func page(_ sections: String, _ change: (String) -> String = { $0 }) throws -> String {
            let rules = change(seal(#"{"summary":"Trout rules","sections":\#(sections)}"#))
            return try words(RegulationsSection(regs: JSONDecoder().decode(Regulations.self, from: Data(rules.utf8))), s, "rules \(rules.count)")
        }
        expect(try page(#"[{"name":"Trout limits","rules":["Five a day"]}]"#), has: ["Trout rules", "Five a day"], never: ["could not be read"])
        expect(try page(#"[{"name":"Trout limits","rules":["Five a day"]},{"name":"Seasons"}]"#), has: ["could not be read completely", "AGFC"], never: ["Five a day"])
        // A whole section that is gone leaves nothing else amiss: only the number of parts tells. Rules without the number may lack one too.
        let closed = #",{"name":"Closed in winter","rules":["No fishing"]}"#
        let both = #"[{"name":"Trout limits","rules":["Five a day"]}\#(closed)]"#
        expect(try page(both), has: ["Five a day", "No fishing"], never: ["could not be read"])
        expect(try page(both) { $0.replacingOccurrences(of: closed, with: "") }, has: ["could not be read completely", "AGFC"], never: ["Five a day"])
        expect(try page(both) { $0.replacingOccurrences(of: #""parts":\d+,"#, with: "", options: .regularExpression) }, has: ["could not be read completely"], never: ["Five a day"])
    }

    /// USGS gauge values say when they were measured; after 3 hours they are marked and no longer stand for the water now.
    func testGaugeReadingsShowTheirAge() throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
        func seen(_ minutes: Double) -> GaugeSeen { GaugeSeen(now.addingTimeInterval(-minutes * 60), now: now) }
        XCTAssertEqual(seen(15).text, "Measured 4:45 PM")
        XCTAssertFalse(seen(180).late)
        XCTAssertEqual(seen(181).text, "Data delayed · measured 1:59 PM")
        XCTAssertEqual(seen(26 * 60).text, "Data delayed · measured Dec 21, 3:00 PM")
        XCTAssertTrue(seen(-30).late)
        // Values measured at the same time share a line; else each has its own, so that none passes for newer or older than it is.
        let old = now.addingTimeInterval(-26 * 3600)
        XCTAssertEqual(GaugeSeen.each([("Flow", now), ("Stage", nil), ("Water temp", now)], now: now).map(\.text), ["Measured 5:00 PM"])
        let mixed = GaugeSeen.each([("Flow", now), ("Stage", nil), ("Water temp", old)], now: now)
        XCTAssertEqual(mixed.map(\.text), ["Flow: measured 5:00 PM", "Water temp: data delayed · measured Dec 21, 3:00 PM"])
        XCTAssertEqual(mixed.map(\.late), [false, true])
        XCTAssertTrue(GaugeSeen.each([("Flow", nil)], now: now).isEmpty)
    }

    /// The home card of a river without a schedule: its values carry their time, and old ones are marked.
    func testGaugeCardShowsItsAge() throws {
        let (s, _) = try store("fresh zero")
        func card(minutes: Double, water: Double? = nil) throws -> String {
            let gauges = [("00060", 815.0, minutes), ("00010", 9.5, water ?? minutes)].map { GaugeSeries(site: "07359002", siteName: "Remmel Dam", param: $0.0, points: [(s.now.addingTimeInterval(-$0.2 * 60), $0.1)]) }
            return try words(TroutWaterCard(id: "ouachita", gauges: gauges).frame(minHeight: 170), s, "gauge card, \(Int(minutes)) min")
        }
        expect(try card(minutes: 45), has: ["815", "Measured 4:15 PM"], never: ["Data delayed"])
        expect(try card(minutes: 26 * 60), has: ["815", "Data delayed", "Dec 21, 3:00 PM"])
        expect(try card(minutes: 45, water: 26 * 60), has: ["Flow: measured 4:15 PM", "Water temp", "Dec 21, 3:00 PM"])
    }

    /// The gauge and lake cards stay within a phone's width: 402 points on an iPhone 16 Pro, less the screen's 16 on each side.
    func testGaugesFitAPhone() throws {
        let (s, _) = try store("fresh zero")
        for id in Rivers.troutWaterIds {
            let sites = try XCTUnwrap(RiverMap.load(id)?.gauges).map(\.usgs)
            let gauges = sites.flatMap { site in
                [("00060", 12815.0), ("00065", 400.25), ("00010", 9.5)].map { p in
                    GaugeSeries(site: site, siteName: site, param: p.0, points: (0..<48).map { (s.now.addingTimeInterval(Double($0 - 47) * 3600), p.1) })
                }
            }
            for width in [343.0, 370, 700] {
                let r = ImageRenderer(content: TroutNowView(id: id, gauges: gauges).environment(s).environment(\.colorScheme, .dark))
                r.proposedSize = .init(width: width, height: nil)
                let image = try XCTUnwrap(r.cgImage)
                XCTAssertLessThanOrEqual(Double(image.width), width, "\(id) at \(width)")
            }
        }
    }

    /// Levels are judged by the clock, each on its own. At 5 PM the reading is from 3 PM, the tailwater from noon and the lake from
    /// yesterday: neither level may stand beside it as if it were current.
    func testOldLevelsDoNotStandBesideACurrentReading() throws {
        let old = "5 PM: reading from 3 PM, tailwater from noon, lake from yesterday 3 PM"
        expect(try now(old), has: ["0.0 of 2", "No recent reading"], never: ["266.34", "455.24", "full pool"])
        let (s, id) = try store("lake measured at 1 PM")
        let levels = try XCTUnwrap(s.feeds[id]).levels(now: s.now)
        XCTAssertEqual(levels.lakeNote, "Data delayed · measured 1:00 PM")
        expect(try now("lake measured at 1 PM"), has: ["455.24", "Data delayed", "1:00 PM", "266.34"])
        expect(try now("levels at 6:01 PM"), has: ["No recent reading"], never: ["266.34"])
    }

    /// A saved weather report never passes for the present, and hours that are over are gone.
    func testOldWeatherSaysHowOldItIs() throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z")), s = FeedStore()
        func period(_ n: Int, _ hours: Double, _ words: String) -> NWSPeriod {
            NWSPeriod(number: n, name: words, startTime: Dates.iso.string(from: now.addingTimeInterval(hours * 3600)), isDaytime: true, temperature: 40, windSpeed: "5 mph", windDirection: "N",
                      shortForecast: words, detailedForecast: nil, probabilityOfPrecipitation: nil)
        }
        func panel(_ hours: Double?, made: Double = 0) throws -> String {
            let w = DamWeather(stationName: "Airport", stationId: "KXYZ", stationMiles: 9, observedAt: hours.map { now.addingTimeInterval(-$0 * 3600) }, description: "Fair", tempF: 50, windMph: 0, gustMph: nil,
                               windFrom: nil, humidity: 80, pressureInHg: 30, hourly: [period(1, -1, "Past hour"), period(2, 0, "Coming hour")], daily: [], radarStation: "KLZK", made: now.addingTimeInterval(-made * 3600))
            return try words(WeatherNow(weather: w, now: now), s, "weather, \(hours.map { "\($0) h" } ?? "undated"), made \(made) h")
        }
        expect(try panel(1), has: ["Right now", "50", "Measured 4:00 PM", "Coming hour"], never: ["Past hour", "Data delayed"])
        expect(try panel(5), has: ["Last observation", "50", "Data delayed"], never: ["Right now"])
        for hours in [30, nil] as [Double?] { expect(try panel(hours), has: ["Last observation", "No recent observation"], never: ["Right now", "Fair", "80%"]) }
        // The forecast has an age of its own: when the report was made.
        expect(try panel(1, made: 3), has: ["Right now", "Coming hour"], never: ["Data delayed"])
        expect(try panel(1, made: 5), has: ["Right now", "Coming hour", "Data delayed · forecast from noon"], never: [])
        expect(try panel(1, made: 25), has: ["Right now", "50"], never: ["Coming hour", "Data delayed"])
        // The same for the next 7 days and the next 24 hours, which are drawn from these lists and this note.
        func report(_ made: Double) -> DamWeather {
            DamWeather(stationName: "Airport", stationId: "KXYZ", stationMiles: 9, observedAt: now, description: "Fair", tempF: 50, windMph: 0, gustMph: nil, windFrom: nil, humidity: 80, pressureInHg: 30,
                       hourly: [period(2, 0, "Coming hour")], daily: [period(3, 4, "Tonight")], radarStation: "KLZK", made: now.addingTimeInterval(-made * 3600))
        }
        for (made, count, note) in [(3, 1, nil), (5, 1, "Data delayed · forecast from noon"), (25, 0, nil)] as [(Double, Int, String?)] {
            let w = report(made)
            XCTAssertEqual([w.hours(now: now).count, w.days(now: now).count], [count, count], "\(made) h")
            XCTAssertEqual(ForecastAge(w.made, now: now).note, note, "\(made) h")
        }
        let days = [period(1, -20, "Yesterday"), period(2, -8, "Today"), period(3, 4, "Tonight")]
        XCTAssertEqual(days.ahead(12, now: now).map(\.name), ["Today", "Tonight"])
        XCTAssertEqual(days.ahead(12, now: now.addingTimeInterval(17 * 3600)).map(\.name), [])
    }

    /// Our generation and rain forecast has an age of its own: when the feed was made. Days that are over are gone.
    func testTheGenerationForecastSaysHowOldItIs() throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "forecast made 4 hours ago" }), now = try XCTUnwrap(Dates.time(c.now))
        let dates = ["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24"], units = (0..<24).map { $0 == 19 ? 1 : 0 }
        func shown(_ hours: Double?) throws -> [String] {
            let (s, id) = try store(c.name)
            var f = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(c.feed.utf8)) as? [String: Any])
            f["generated_at"] = hours.map { Dates.iso.string(from: now.addingTimeInterval(-$0 * 3600)) }
            f["forecast"] = dates.map { ["date": $0, "p_generate": 0.8, "likely_units": units, "hourly_p": Array(repeating: 0.1, count: 24)] as [String: Any] }
            f["rain_forecast"] = dates.map { ["date": $0, "rain_in": 0.5, "pop": 70] as [String: Any] }
            f["usace_release_forecast"] = dates.map { ["date": $0, "release_cfs": 4321, "approx_unit_hours": 5] as [String: Any] }
            let feed = try FeedCheck.parse(JSONSerialization.data(withJSONObject: f), id: id)
            s.feeds[id] = feed
            XCTAssertEqual(feed.outlookDays(now: s.now).count, hours.map { $0 <= 24 } == true ? 3 : 0)
            let age = hours.map { "\($0) h" } ?? "undated"
            return [try words(ForecastView(feed: feed, damId: id), s, "forecast tab, \(age)"), try words(NowView(feed: feed, damId: id), s, "now tab, \(age)")]
        }
        let fresh = try shown(1), late = try shown(5)
        expect(fresh[0], has: ["80%", "70%", "4,321"], never: ["Data delayed · forecast", "Dec 21"])
        expect(fresh[1], has: ["Likely 1 unit"], never: ["Data delayed · forecast", "delayed forecast"])
        expect(late[0], has: ["80%", "70%", "4,321", "Data delayed · forecast from noon"])
        expect(late[1], has: ["Likely 1 unit", "Data delayed · forecast from noon", "(delayed forecast from noon)"]) // also in "Today and tomorrow"
        #if os(macOS)
        expect(try words(RiverDisplayView().frame(height: 1080), try store(c.name).0, "tv, forecast 4 h", width: 1920), has: ["delayed forecast from 1:00 PM"])
        #endif
        for hours in [25, nil] as [Double?] { for page in try shown(hours) { expect(page, has: ["Forecast unavailable"], never: ["70%", "4,321", "Likely 1 unit", "forecast from"]) } }
    }

    /// Nothing whole is saved, so the damaged file on screen is the newest there is: an older damaged one or a lost network keeps it.
    func testADamagedFileOnScreenIsNotReplacedByAnOlderOne() async throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z")), id = "ouachita"
        Dates.now = { now }
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        let s = ownStore()
        func rules(_ made: String, river: String = "ouachita") -> Data { // no "sections": damaged
            Data(#"{"generated_at":"\#(made)","water":{"id":"\#(river)","name":"Ouachita River"},"regulations":{"summary":"\#(made)"}}"#.utf8)
        }
        for (answer, want) in [(rules("2026-12-22T22:50:00Z"), "2026-12-22T22:50:00Z"), (rules("2026-12-22T22:40:00Z"), "2026-12-22T22:50:00Z"), (nil, "2026-12-22T22:50:00Z"),
                               (rules("2026-12-22T22:55:00Z", river: "spring_river"), "2026-12-22T22:50:00Z"), (rules("2026-12-22T22:55:00Z"), "2026-12-22T22:55:00Z")] as [(Data?, String)] {
            SimulatedServer.files = answer.map { ["\(id).json": $0] } ?? [:]
            await s.loadFishing()
            XCTAssertEqual(s.fishing[id]?.regulations?.summary, want)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: s.cacheDir.appendingPathComponent("fishing/\(id).json").path), "a damaged file is never saved")
        // A damaged file that doesn't say when it was made may be shown while there is nothing else, but it never replaces one that is shown.
        let t = ownStore()
        for (made, want) in [("", ""), ("yesterday", ""), ("2026-12-22T22:50:00Z", "2026-12-22T22:50:00Z"), ("", "2026-12-22T22:50:00Z")] {
            SimulatedServer.files = ["\(id).json": rules(made)]
            await t.loadFishing()
            XCTAssertEqual(t.fishing[id]?.regulations?.summary, want, made)
        }
    }

    /// Two screens ask for the rules at the same time and the answers cross: the newer one stays, whichever comes last. These are
    /// damaged, so nothing is saved and only the store itself can tell which is newer.
    func testRulesAskedForTwiceAtOnceKeepTheNewer() async throws {
        let now = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z")), id = "ouachita"
        Dates.now = { now }
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:]; SimulatedServer.inTurn = [:] }
        func rules(_ made: String) -> Data {
            Data(#"{"generated_at":"\#(made)","water":{"id":"\#(id)","name":"Ouachita River"},"regulations":{"summary":"\#(made)"}}"#.utf8)
        }
        let old = "2026-12-22T22:40:00Z", new = "2026-12-22T22:50:00Z"
        SimulatedServer.files = ["\(id).json": rules(new)] // if the app these tests run in takes one of the turns
        for (first, second) in [(old, new), (new, old)] {
            let s = ownStore()
            SimulatedServer.inTurn = ["\(id).json": [(rules(first), 0.6), (rules(second), 0)]] // the first to ask is answered last
            async let a: Void = s.loadFishing()
            async let b: Void = s.loadFishing()
            _ = await (a, b)
            XCTAssertEqual(SimulatedServer.inTurn["\(id).json"]?.count, 0, "both asked")
            XCTAssertEqual(s.fishing[id]?.regulations?.summary, new)
        }
    }

    /// The same for a river's readings, in the app and on a watch face.
    func testUndatedReadingsReplaceNothing() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" }), now = try XCTUnwrap(Dates.time(c.now))
        Dates.now = { now }
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        func answer(_ made: String, _ code: String) -> Data { // the SWPA code tells the answers apart; no number of parts: damaged
            var f = try! JSONSerialization.jsonObject(with: Data(c.feed.utf8)) as! [String: Any], dam = f["dam"] as! [String: Any]
            f["parts"] = nil; f["generated_at"] = made; dam["swpa_code"] = code; f["dam"] = dam
            return try! JSONSerialization.data(withJSONObject: f)
        }
        let s = ownStore(), folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for (made, name, want) in [("", "one", "one"), ("", "two", "one"), ("2026-12-22T22:50:00Z", "three", "three"), ("?", "four", "three"), ("2026-12-22T22:40:00Z", "five", "three")] {
            SimulatedServer.files = ["\(c.id).json": answer(made, name)]
            await s.refresh(dam: c.id)
            XCTAssertEqual(s.feeds[c.id]?.dam.swpaCode, want)
            let face = await WatchFace.feed(c.id, folder: folder) { answer(made, name) }
            XCTAssertEqual(face?.dam.swpaCode, want)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: s.cacheDir.appendingPathComponent("\(c.id).json").path), "a damaged file is never saved")
    }

    /// Answers straight from USGS and the Corps. What they don't hold, or hold for another gauge, takes nothing away.
    func testDirectReadingsMustBeWhatWasAsked() async throws {
        let start = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z")), sites = ["07359002", "07359610"]
        var now = start
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        func list(_ site: String, _ param: String, _ value: String?, minutes: Double) -> String {
            let point = value.map { #"{"value":"\#($0)","dateTime":"\#(Dates.iso.string(from: start.addingTimeInterval(minutes * 60)))"}"# } ?? ""
            return #"{"sourceInfo":{"siteName":"A gauge","siteCode":[{"value":"\#(site)"}]},"variable":{"variableCode":[{"value":"\#(param)"}],"noDataValue":-999999},"values":[{"value":[\#(point)]}]}"#
        }
        /// The answer an hour and a half after the last one, when the app may ask USGS again, as "site param value".
        func ask(_ lists: [String]) async -> [String]? {
            now.addTimeInterval(5400)
            let at = now
            Dates.now = { at }
            SimulatedServer.files = ["iv": Data(#"{"value":{"timeSeries":[\#(lists.joined(separator: ","))]}}"#.utf8)]
            return try? await USGSClient.series(sites: sites, params: "00060,00065").map { "\($0.site) \($0.param) \($0.latest!.1)" }.sorted()
        }
        let a = sites[0], b = sites[1]
        let nothing = await ask([list("07076000", "00060", "5", minutes: 0)])
        XCTAssertNil(nothing, "another gauge is no answer")
        let first = await ask([list(a, "00060", "300", minutes: 0), list(a, "00065", "2.5", minutes: 0), list(b, "00060", "40", minutes: 0)])
        XCTAssertEqual(first, ["\(a) 00060 300.0", "\(a) 00065 2.5", "\(b) 00060 40.0"])
        for lists in [[], [list("07076000", "00060", "9999", minutes: 5)], [list(a, "00010", "9", minutes: 5)], [list(a, "00060", nil, minutes: 5)], [list(a, "00060", "250", minutes: -30)]] {
            let kept = await ask(lists)
            XCTAssertEqual(kept, first, lists.first ?? "empty")
        }
        let part = await ask([list(a, "00060", "9000", minutes: 20)])
        XCTAssertEqual(part, ["\(a) 00060 9000.0", "\(a) 00065 2.5", "\(b) 00060 40.0"], "the rest keeps its own time")

        Dates.now = { start }
        let series = "Norfork_Dam.Flow-Plant.Ave.1Hour.1Hour.CCP-Comp"
        for (name, count) in [(series, 1), ("Beaver_Dam.Flow-Plant.Ave.1Hour.1Hour.CCP-Comp", nil)] as [(String, Int?)] {
            SimulatedServer.files = ["timeseries": Data(#"{"name":"\#(name)","values":[[\#(Int(start.timeIntervalSince1970 - 3600) * 1000),3000,0]]}"#.utf8)]
            let got = try? await CorpsLive.series(series)
            XCTAssertEqual(got?.count, count, name)
        }
    }

    /// R-01: with our server gone, a phone asks the Corps itself, but not on every refresh.
    func testAgenciesAreAskedSparingly() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "stale zero" }), start = try XCTUnwrap(Dates.time(c.now)).addingTimeInterval(3 * 3600)
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); SimulatedServer.files = [:] }
        let s = ownStore()
        SimulatedServer.files = ["\(c.id).json": Data(c.feed.utf8), "timeseries": Data("{}".utf8)]
        // Waits of 10 and then 20 minutes, each up to a quarter longer.
        for (minute, want) in [(0, true), (5, false), (13, true), (30, false), (39, true)] as [(Double, Bool)] {
            Dates.now = { start.addingTimeInterval(minute * 60) }
            SimulatedServer.served = []
            await s.refresh(dam: c.id)
            XCTAssertEqual(SimulatedServer.served.contains("timeseries"), want, "minute \(minute)")
        }
    }

    /// A file for another river or gauge is no answer, whatever kind it is.
    func testAnotherRiversFileIsNoAnswer() {
        let good = ["greers_ferry.json": "{'dam':{'id':'greers_ferry'}}", "greers_ferry_history.json": "{'dam':'greers_ferry'}", "maps/ouachita.json": "{'id':'ouachita'}", "gauges/07076000.json": "{'site':'07076000'}",
                    "fishing/greers_ferry.json": "{'dam':{'id':'greers_ferry'}}", "fishing/ouachita.json": "{'water':{'id':'ouachita'}}", "guides/norfork.json": "{'dam_id':'norfork'}",
                    "local/norfork.json": "{'river':'norfork'}", "weather/norfork.json": "{'river':'norfork'}", "hatches/norfork.json": "{'river':'norfork'}", "water_temp/norfork.json": "{'river':'norfork'}"]
        func ours(_ path: String, _ t: String) -> Bool { FeedWhole.ours(path, Data(t.replacingOccurrences(of: "'", with: "\"").utf8)) }
        for (path, t) in good {
            XCTAssertTrue(ours(path, t), path)
            for bad in [t.replacingOccurrences(of: ":'[a-z_0-9]+'", with: ":'beaver'", options: .regularExpression), "{}", "null", "[]"] where path != "weather/norfork.json" || bad != "{}" { // older weather files don't name it
                 XCTAssertFalse(ours(path, bad), "\(path) \(bad)") }
        }
        XCTAssertTrue(ours("index.json", "{'dams':[]}"))
        XCTAssertFalse(ours("index.json", "null"))
    }

    /// S-07, S-08: the short "next" on a watch face says when it is a forecast or a schedule that was not rechecked.
    func testWatchFaceNextIsMarked() throws {
        var seen = Set<String>()
        for c in try ParityTests.cases() {
            let now = try XCTUnwrap(Dates.time(c.now))
            guard let f = try? FeedCheck.parse(Data(c.feed.utf8), id: c.id), let w = f.nextGeneration(now: now).window else { continue }
            let mark = !w.scheduled ? w.from == nil ? "(forecast)" : "(delayed forecast from \(w.from!))" : w.old ? "(not verified)" : ""
            let next = WatchFace(date: now, feed: f).nextStart ?? ""
            XCTAssertTrue(mark.isEmpty ? !next.contains("(") : next.hasSuffix(mark), "\(c.name): \(next)")
            seen.insert(mark.replacingOccurrences(of: #" from [^)]*"#, with: "", options: .regularExpression))
        }
        XCTAssertEqual(seen, ["", "(forecast)", "(delayed forecast)", "(not verified)"])
    }

    /// Our server is down, but the Corps gives a fresh measured zero: "later today" then rests on an old forecast, and says so.
    func testAFreshReadingBesideAnOldForecast() throws {
        let (s, id) = try store("fresh zero")
        var f = try XCTUnwrap(s.feeds[id])
        let later = s.now.addingTimeInterval(4 * 3600), odds = (0..<24).map { Optional($0 >= 22 ? 0.9 : 0.1) }
        f = try FeedCheck.parse(Data(edited(try XCTUnwrap(try ParityTests.cases().first { $0.name == "fresh zero" }).feed) {
            $0["schedule"] = []
            $0["forecast"] = [["date": "2026-12-22", "p_generate": 0.9, "hourly_p": odds, "likely_units": odds.map { $0! > 0.5 ? 1 : 0 }]]
        }.utf8), id: id)
        f.current = Current(hourStart: Dates.iso.string(from: later.addingTimeInterval(-2 * 3600)), genMwh: 0, unitsEquiv: 0, turbineCfs: 20, spillCfs: 0, releaseCfs: 20, lastLake: nil, lakeAt: nil,
                            lastTailwater: nil, tailwaterAt: nil, lastLakeVsFull: nil, liveFromCorps: true)
        Dates.now = { later }
        XCTAssertEqual(f.genStatus(now: later), .soon)
        XCTAssertTrue(f.caution(now: later).contains("delayed forecast from 4:50 PM"), f.caution(now: later))
        let face = WatchFace(date: later, feed: f)
        XCTAssertEqual([face.word, face.line], ["LATER?", "Later today?"])
        XCTAssertEqual(face.nextStart, "Today 10pm (delayed forecast from 4:50 PM)")
        // The face is made in advance: it marks the forecast from the moment it is 3 hours old, not from the next hour on.
        f.schedule = []
        let made = try XCTUnwrap(f.generatedAt.flatMap(Dates.time))
        let faces = WatchFace.timeline(f, damId: id, now: made.addingTimeInterval(2.9 * 3600))
        XCTAssertEqual(faces.first { $0.nextStart?.contains("delayed") == true }?.date, made.addingTimeInterval(3 * 3600 + 1))
        XCTAssertTrue(faces.contains { $0.date == made.addingTimeInterval(24 * 3600 + 1) && $0.nextStart == nil })
        // Every tab of the river says so, not only Now.
        XCTAssertTrue(f.laterIsOldForecast(now: later))
        let fresh = made.addingTimeInterval(2 * 3600)
        f.current = Current(hourStart: Dates.iso.string(from: made.addingTimeInterval(-3600)), genMwh: 0, unitsEquiv: 0, turbineCfs: 20, spillCfs: 0, releaseCfs: 20, lastLake: nil, lakeAt: nil,
                            lastTailwater: nil, tailwaterAt: nil, lastLakeVsFull: nil, liveFromCorps: true)
        XCTAssertEqual(f.genStatus(now: fresh), .soon)
        XCTAssertFalse(f.laterIsOldForecast(now: fresh))
    }
    private func edited(_ feed: String, _ change: (inout [String: Any]) -> Void) throws -> String {
        var f = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(feed.utf8)) as? [String: Any])
        change(&f)
        return String(decoding: try JSONSerialization.data(withJSONObject: f), as: UTF8.self)
    }

    /// A list of rivers that lost one still names all four, and rules that never came are not "loading" for ever.
    func testNothingIsLeftOutWithoutAWord() throws {
        let short = FeedIndex(generatedAt: "", dams: [DamSummary(id: "norfork", name: "Norfork", river: "North Fork River")], troutWaters: nil).withEveryDam
        XCTAssertEqual(Set(short.dams.map(\.id)), Set(FeedCheck.identity.keys))
        XCTAssertEqual(short.dams.count, 4)
        expect(try words(RegulationsSection(regs: nil), FeedStore(), "rules, none"), has: ["could not be read completely", "AGFC"])
    }

    /// S-10: a reading saved at noon and no signal at 5 PM; nothing saved; and a damaged answer. Never an example reading.
    func testWatchFaceWithoutSignal() async throws {
        let c = try XCTUnwrap(try ParityTests.cases().first { $0.name == "stale zero" }), now = try XCTUnwrap(Dates.time(c.now))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func face(_ answer: String?) async -> WatchFace {
            let f = await WatchFace.feed(c.id, folder: folder) {
                guard let answer else { throw URLError(.notConnectedToInternet) }
                return Data(answer.utf8)
            }
            return WatchFace.timeline(f, damId: c.id, now: now)[0]
        }
        let nothing = await face(nil)
        XCTAssertEqual([nothing.line, nothing.word], ["Unavailable", "?"])
        XCTAssertNil(nothing.releaseCfs)
        XCTAssertNil(nothing.next)
        _ = await face(c.feed)
        for answer in [nil, "", "{\"dam\":", "{}", "<html>"] {
            let f = await face(answer)
            XCTAssertEqual([f.line, f.word], ["Delayed · 5h old", "5h old"], answer ?? "no signal")
            XCTAssertNil(f.releaseCfs)
        }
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

    /// B2-APL-04: the metered bars over today's schedule. Hour 6 is missing, 5 a measured zero, 7 a run.
    func testAppleTVChartTellsMissingFromZero() throws {
        let (s, _) = try store("fresh zero")
        let mw = (0..<24).map { $0 == 7 ? 96 : 0 } as [Double?]
        func bars(_ actual: [Double?]?, nowHour: Int = 16) -> some View {
            TodayBars(hours: mw.map { HourCell(mw: $0, p: nil) }, posted: true, actual: actual, maxMw: 96, nowHour: nowHour).frame(height: 150)
        }
        var missing = mw
        missing[6] = nil
        let grey = try XCTUnwrap(try changed(bars(mw), bars(missing), s, "tv chart, hour 6", width: 960), "a missing hour looks like zero")
        XCTAssertEqual((grey.lowerBound + grey.upperBound) / 2, 6.5 / 24, accuracy: 0.02)
        XCTAssertLessThan(grey.upperBound - grey.lowerBound, 1.0 / 24)
        // And over a run scheduled for the same hour.
        var unread = mw
        unread[7] = nil
        let over = try XCTUnwrap(try changed(bars(nil), bars(unread), s, "tv chart, missing over a run", width: 960), "the orange bar hides the missing mark")
        XCTAssertEqual((over.lowerBound + over.upperBound) / 2, 7.5 / 24, accuracy: 0.02)
        // A measured zero has a mark of its own, so it is not the same as an hour nobody has reported yet.
        XCTAssertNotNil(try changed(bars(mw, nowHour: 5), bars(missing, nowHour: 5), s, "tv chart, hour 6 still ahead", width: 960, height: 0.01))
    }

    /// S-07 and S-08 on the Apple TV.
    func testAppleTVSchedulesAndOdds() throws {
        let before = UserDefaults.standard.string(forKey: "tv.damId")
        defer { UserDefaults.standard.set(before, forKey: "tv.damId") }
        UserDefaults.standard.set("greers_ferry", forKey: "tv.damId")
        func tv(_ name: String) throws -> String { try words(RiverDisplayView().frame(height: 1080), try store(name).0, "tv, \(name)", width: 1920) }
        expect(try tv("schedule last checked yesterday"), has: ["verification unavailable", "Dec 21, 5:00 PM"], never: quiet)
        expect(try tv("20% for the day, 40% in one hour"), has: ["Schedule unavailable; forecast generation", "20%", "highest hour 40%"], never: quiet + ["probability 40%"])
        expect(try tv("unverified day of zeros"), has: ["Schedule not verified"], never: quiet + ["No generation scheduled"])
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

    // Batch 3: unverified schedules, forecast odds and weather alerts. Words that must never come out of a forecast or an old schedule:
    private let quiet = ["None planned", "Nothing planned", "Likely calm", "Likely no generation"]

    /// S-07: the last real check was yesterday at 5 PM; the feed also claims one at 5:30 PM, after it was made.
    func testAnOldScheduleSaysSo() throws {
        let old = ["verification unavailable", "Dec 21, 5:00 PM"]
        for name in ["schedule last checked yesterday", "schedule check later than the feed"] {
            let (s, id) = try store(name)
            let f = try XCTUnwrap(s.feeds[id])
            expect(try home(name), has: old + ["Today 6pm", "schedule not verified"], never: quiet)
            expect(try now(name), has: old + ["The schedule has not been verified", "(not verified)"], never: quiet + ["Checked with SWPA"])
            expect(try words(ScheduleView(feed: f, damId: id), s, "schedule, \(name)"), has: old, never: ["Checked with SWPA", "5:30"])
        }
        let (s, id) = try store("old schedule, rechecked now")
        expect(try words(ScheduleView(feed: try XCTUnwrap(s.feeds[id]), damId: id), s, "schedule, rechecked"), has: ["Checked with SWPA: 4:50 PM"], never: ["verification unavailable"])
        // The screen stays on the same feed past three hours.
        let (late, lid) = try store("old schedule, rechecked now", minutesLater: 171)
        expect(try words(ScheduleView(feed: try XCTUnwrap(late.feeds[lid]), damId: lid), late, "schedule, 171 min later"), has: ["verification unavailable", "4:50 PM"], never: ["Checked with SWPA"])
    }

    /// The feed's days are Central days. On a phone further west, midnight in Arkansas is still the evening before.
    func testDayNamesOnAPhoneWestOfTheRiver() throws {
        setenv("TZ", "America/Los_Angeles", 1); NSTimeZone.resetSystemTimeZone() // setting NSTimeZone.default doesn't reach .formatted()
        defer { unsetenv("TZ"); NSTimeZone.resetSystemTimeZone() }
        let day = try XCTUnwrap(Dates.day.date(from: "2026-12-24"))
        XCTAssertEqual(day.formatted(.dateTime.weekday(.wide).month().day()), "Wednesday, Dec 23") // the phone really is there
        XCTAssertEqual(day.formatted(Dates.style.weekday(.wide).month().day()), "Thursday, Dec 24")
        XCTAssertEqual(day.formatted(Dates.style.weekday(.abbreviated)), "Thu")
        let (s, id) = try store("old schedule, rechecked now")
        expect(try words(ScheduleView(feed: try XCTUnwrap(s.feeds[id]), damId: id), s, "schedule, phone in Los Angeles"), has: ["Tuesday, Dec 22", "WED"], never: ["Monday, Dec 21"])
    }

    /// S-08: 20% for tomorrow with no schedule, and one hour at 40%.
    func testForecastIsNeverAQuietDay() throws {
        let name = "20% for the day, 40% in one hour", gap = ["schedule unavailable", "forecast generation probability 20%", "highest hour 40%"]
        let never = quiet + ["probability 40%"]
        expect(try home(name), has: gap, never: never)
        expect(try now(name), has: gap + ["Possible generation", "no confirmed schedule"], never: never)
        let (s, id) = try store(name)
        expect(try words(ForecastView(feed: try XCTUnwrap(s.feeds[id]), damId: id), s, "forecast, odds"), has: gap, never: never)
    }

    func testNoOddsAreGreen() {
        for p in 0...100 {
            let c = RiverPalette.risk(Double(p) / 100).resolve(in: EnvironmentValues())
            XCTAssertTrue(c.green <= c.red || c.green <= c.blue, "\(p)%")
        }
    }

    func testSharedTextLeadsWithAnUnverifiedSchedule() throws {
        func text(_ name: String) throws -> String {
            let (s, id) = try store(name)
            let f = try XCTUnwrap(s.feeds[id]), day = "2026-12-22"
            return ScheduleShare.text(damName: "Greers Ferry", river: "Little Red River", longDate: "Tuesday, December 22", mw: try XCTUnwrap(f.scheduledMw(day)),
                                      unitMw: f.dam.unitMw, check: f.scheduleCheck(day))
        }
        XCTAssertTrue(try text("schedule last checked yesterday").hasPrefix("Greers Ferry (Little Red River), Tuesday, December 22: Previously published schedule — verification unavailable. Last verified: Dec 21, 5:00 PM. It showed: generating 6pm–7pm"))
        XCTAssertTrue(try text("old schedule, rechecked now").contains(" Checked with SWPA: 4:50 PM."))
    }

    /// SWPA pages read by this device: a newer check counts even when nothing changed, and an older copy never replaces a newer one.
    func testPagesKeepTheTimeTheyWereRead() throws {
        let (s, id) = try store("schedule last checked yesterday")
        let f = try XCTUnwrap(s.feeds[id]), day = "2026-12-22", mw = try XCTUnwrap(f.scheduledMw(day)).map { $0.map { Int($0) } }
        XCTAssertEqual(f.scheduleCheck(day)?.old, true)
        XCTAssertEqual(f.withSchedule([day: mw], checked: [day: s.now]).scheduleCheck(day)?.text, "Checked with SWPA: 5:00 PM")
        let zero = [Int?](repeating: 0, count: 24)
        for at in [[:], [day: s.now.addingTimeInterval(-48 * 3600)]] { XCTAssertEqual(f.withSchedule([day: zero], checked: at).scheduledMw(day), f.scheduledMw(day)) }
        s.addPages([day: ["GFD": mw]], checked: [day: s.now])
        s.addPages([day: ["GFD": zero]], checked: [day: s.now.addingTimeInterval(-60)])
        XCTAssertEqual(s.livePages[day]?["GFD"], mw)
        s.addPages([day: ["NFD": zero]], checked: [day: s.now.addingTimeInterval(60)]) // a page that lost a dam
        XCTAssertEqual(s.livePages[day]?["GFD"], mw)
        // A check later than the file that reports it never happened.
        let file = SWPAFeed(generatedAt: "", pages: [:], checkedAt: ["a": "2026-12-22T22:50:00Z", "b": "2026-12-22T22:51:00Z", "c": "?"])
        XCTAssertEqual(file.checks(upTo: try XCTUnwrap(Dates.time("2026-12-22T22:50:00Z"))).keys.sorted(), ["a"])
    }

    /// S-09: "no warnings" needs an answer. Anything else says that alerts are unavailable; a warning seen earlier stays,
    /// marked as not verified, until it ends.
    func testFailedAlertCheckIsNotNoWarnings() async throws {
        let place = [-91.0, 35.0], file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("alerts_35.0000,-91.0000.json")
        try? FileManager.default.removeItem(at: file)
        URLProtocol.registerClass(SimulatedServer.self)
        defer { URLProtocol.unregisterClass(SimulatedServer.self); try? FileManager.default.removeItem(at: file) }
        var clock = try XCTUnwrap(Dates.time("2026-12-22T23:00:00Z"))
        /// The answer to a check ten minutes after the last one. Nil = the service fails.
        func ask(_ answer: String?) async -> WeatherAlerts {
            clock.addTimeInterval(600)
            let now = clock
            Dates.now = { now }
            SimulatedServer.files = answer.map { ["active": Data($0.utf8)] } ?? [:]
            return await WeatherClient.alerts(at: place)
        }
        func banner(_ a: WeatherAlerts, _ picture: String) throws -> String { try words(AlertsList(alerts: a, expanded: true), FeedStore(), picture) }
        for bad in [nil, "", "<html>", "[]", "{}", #"{"title":"Not found"}"#, #"{"features":null}"#, #"{"features":[{"properties":{}}]}"#, #"{"features":[{"properties":{"id":"1","event":" "}}]}"#] {
            let a = await ask(bad)
            XCTAssertFalse(a.current, bad ?? "no answer")
            XCTAssertTrue(a.list.isEmpty)
        }
        expect(try banner(await ask(nil), "alerts, failed"), has: ["Weather alerts unavailable", "There may be warnings"], never: ["No active warnings"])
        let none = await ask(#"{"features":[]}"#)
        expect(try banner(none, "alerts, none"), has: ["No active warnings reported", Dates.clock(clock)], never: ["unavailable"])
        let ends = Dates.iso.string(from: clock.addingTimeInterval(3 * 3600))
        let flood = await ask(#"{"features":[{"properties":{"id":"1","event":"Flash Flood Warning","headline":"Flash Flood Warning until tonight","description":"Heavy rain.","ends":"\#(ends)"}}]}"#)
        let seen = Dates.clock(clock)
        expect(try banner(flood, "alerts, warning"), has: ["Flash Flood Warning", "Heavy rain"], never: ["not currently verified", "unavailable", "No active warnings"])
        let saved = await ask(nil)
        expect(try banner(saved, "alerts, saved warning"), has: ["Weather alerts unavailable", "may be out of date", "Saved \(seen)", "not currently verified", "Flash Flood Warning"], never: ["No active warnings"])
        // B3-AND-01: a damaged answer is a failed check too. It never replaces the saved warning.
        for bad in ["{features:[]}", #"{"features":[{"properties":{"event":42}}]}"#, #"{"features":[{"properties":{"id":"1","event":42}}]}"#, #"{"features":[{"properties":{"id":"1","event":"Flood Warning","ends":42}}]}"#, #"{"features":[]"#, #"{"features":[42]}"#] {
            _ = await ask(#"{"features":[{"properties":{"id":"1","event":"Flash Flood Warning","ends":"\#(ends)"}}]}"#)
            let kept = await ask(bad)
            XCTAssertFalse(kept.current, bad)
            XCTAssertEqual(kept.list.map(\.properties.event), ["Flash Flood Warning"], bad)
        }
        clock.addTimeInterval(3 * 3600)
        let ended = await ask(nil)
        XCTAssertFalse(ended.current)
        XCTAssertTrue(ended.list.isEmpty, "a warning that has ended is dropped")
        expect(try words(AlertsList(alerts: nil), FeedStore(), "alerts, checking"), has: ["Checking for weather alerts"], never: ["No active warnings"])
    }

    func testWrongRiverIsRefused() throws {
        let (s, id) = try store("wrong river")
        XCTAssertNil(s.feeds[id])
    }
}

extension XCTAttachment {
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
    /// Answers for one file, one for each request in turn, sent after so many seconds.
    nonisolated(unsafe) static var inTurn: [String: [(Data, TimeInterval)]] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        if Self.inTurn[url.lastPathComponent]?.isEmpty == false, let (data, wait) = Self.inTurn[url.lastPathComponent]?.removeFirst() {
            return perform(#selector(send), with: data, afterDelay: wait)
        }
        let data = Self.files[url.lastPathComponent]
        if data != nil { Self.served.insert(url.lastPathComponent) }
        send(data)
    }
    @objc private func send(_ data: Data?) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
