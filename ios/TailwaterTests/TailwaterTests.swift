import XCTest
@testable import Tailwater

final class TailwaterTests: XCTestCase {
    private func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
        return try Data(contentsOf: url)
    }

    func testDecodesFeed() throws {
        let feed = try FeedCheck.parse(fixture("greers_ferry", "json"), id: "greers_ferry")
        XCTAssertEqual(feed.dam.swpaCode, "GFD")
        XCTAssertEqual(feed.forecast.count, 7)
        XCTAssertEqual(feed.forecast[0].hourlyP.count, 24)
        XCTAssertFalse(feed.hours.isEmpty)
        XCTAssertNotNil(feed.forecastMeta?.backtest?.dayAccuracy)
    }

    func testDecodesLocalInfo() throws {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let info = try d.decode(LocalInfo.self, from: fixture("local_bull_shoals", "json"))
        XCTAssertEqual(info.emergency?.callFirst, "911")
        XCTAssertNotNil(Phone.url(info.emergency?.agfc?.phone))
        XCTAssertEqual(info.safety?.riseTimes?.first(where: { $0.place == "Cotter" })?.hours, 4.5)
        XCTAssertEqual(info.safety?.riseTimes?.first?.hoursLabel, "45 min")
        XCTAssertFalse(info.services?.camping?.isEmpty ?? true)
        XCTAssertNotNil(Phone.url("911"))
        XCTAssertNil(Phone.url("12"))
    }

    func testScheduleShareText() {
        var mw = [Double?](repeating: 0, count: 24)
        for h in 14..<18 { mw[h] = 96 }
        let t = ScheduleShare.text(damName: "Greers Ferry", river: "Little Red River", longDate: "Saturday, December 13", mw: mw, unitMw: 48)
        XCTAssertTrue(t.contains("generating 2pm–6pm, up to 2 units (384 MWh scheduled)"), t)
        let off = ScheduleShare.text(damName: "Beaver", river: "White River", longDate: "Sunday", mw: Array(repeating: 0, count: 24), unitMw: 56)
        XCTAssertTrue(off.contains("no generation scheduled"), off)
        // Missing hours are never called "no generation".
        let holes = ScheduleShare.text(damName: "Beaver", river: "White River", longDate: "Sunday", mw: [nil] + Array(repeating: 0, count: 23), unitMw: 56)
        XCTAssertTrue(holes.contains("schedule incomplete. 1 hour is missing"), holes)
        var late = [Double?](repeating: 0, count: 24); late[23] = 40
        XCTAssertTrue(ScheduleShare.text(damName: "N", river: "R", longDate: "D", mw: late, unitMw: 41).contains("11pm–12am"))
    }

    func testHoursInWords() {
        XCTAssertEqual(NextGen.stretches(Array(0..<24)), "all day")
        XCTAssertEqual(NextGen.stretches(Array(0..<23)), "12am–11pm")
        XCTAssertEqual(NextGen.stretches([6, 7, 23]), "6am–8am, 11pm–12am")
        var off = HourCell(), on = HourCell(), none = HourCell()
        off.scheduled = true
        (on.on, on.units, on.scheduled, on.old) = (true, 1, true, true)
        none.unknown = true
        XCTAssertEqual(NextGen.words(Array(repeating: off, count: 24)), "no generation scheduled")
        XCTAssertEqual(NextGen.words((0..<24).map { (14..<16).contains($0) ? on : off }), "generation scheduled 2pm–4pm (schedule not verified)")
        XCTAssertEqual(NextGen.words(Array(repeating: none, count: 24)), "no schedule or forecast all day")
    }

    /// A device asks an agency itself at most every 10 minutes, less and less often while that brings nothing, and at least hourly.
    func testDirectQuestionsWaitLongerEachTime() async {
        let start = Date(timeIntervalSince1970: 1_800_000_000), before = Dates.now
        defer { Dates.now = before }
        let asks = DirectAsk(chance: { 0 })
        func asked(_ minute: Double, _ answer: Result<Int?, Error> = .success(nil)) async -> Bool {
            Dates.now = { start.addingTimeInterval(minute * 60) }
            var did = false
            _ = await asks.ask("corps") { did = true; return try answer.get() }
            return did
        }
        for (minute, want) in [(0, true), (9, false), (10, true), (29, false), (30, true), (69, false), (70, true), (129, false), (130, true), (189, false), (190, true)] as [(Double, Bool)] {
            let did = await asked(minute)
            XCTAssertEqual(did, want, "minute \(minute)")
        }
        // After an answer it is 10 minutes again; without a signal nobody was asked; after a weak one two minutes are enough; a clock
        // moved back holds nothing up.
        for (minute, answer, want) in [(250, .success(5), true), (259, .success(5), false), (260, .failure(URLError(.notConnectedToInternet)), true), (261, .failure(URLError(.timedOut)), true), (262, .success(5), false), (263, .success(5), true), (100, .success(5), true)] as [(Double, Result<Int?, Error>, Bool)] {
            let did = await asked(minute, answer)
            XCTAssertEqual(did, want, "minute \(minute)")
        }
        // Two screens at once: one question, and the second waits until its answer is there.
        let two = DirectAsk()
        async let slow = two.ask("gauge") { () async throws -> Int? in try await Task.sleep(for: .milliseconds(500)); return 1 }
        try? await Task.sleep(for: .milliseconds(100))
        let begun = ContinuousClock.now
        let second = await two.ask("gauge") { 2 }
        XCTAssertNil(second)
        XCTAssertGreaterThan(ContinuousClock.now - begun, .milliseconds(250))
        let one = await slow
        XCTAssertEqual(one, 1)
    }

    /// Bull Shoals always lets a minimum flow through, on part of one unit. That is not a run from 12am to 12am.
    func testMinimumFlowIsNotARun() {
        func text(_ mw: [Double?]) -> String { ScheduleShare.text(damName: "Bull Shoals", river: "White River", longDate: "Sunday", mw: mw, unitMw: 49) }
        var mw = [Double?](repeating: 15, count: 24)
        let low = text(mw)
        XCTAssertTrue(low.contains(": low output only (under half a unit)."), low)
        for h in 14..<18 { mw[h] = 98 }
        let run = text(mw)
        XCTAssertTrue(run.contains("generating 2pm–6pm, up to 2 units (692 MWh scheduled)"), run)
        #if os(macOS)
        XCTAssertEqual(tomorrowLine(mw, unitMw: 49, old: false, nil), "Scheduled: 2pm–6pm")
        XCTAssertEqual(tomorrowLine([Double?](repeating: 15, count: 24), unitMw: 49, old: false, nil), "Low output scheduled")
        #endif
    }

    /// The chart ends at the newest reading while that is on time. Once it is late, the hours since then are gaps, so the
    /// chart never passes for the last 48 hours when it stops yesterday.
    func testLast48HoursGoByTheClock() throws {
        let feed = try FeedCheck.parse(fixture("greers_ferry", "json"), id: "greers_ferry"), newest = try XCTUnwrap(feed.hours.last?.start)
        func hours(_ after: Double) -> [HourObs] { feed.last48(now: newest.addingTimeInterval(after * 3600)) }
        for late in [1.5, 4, 4.1, 10.5, 60] {
            let h = hours(late), end = late <= 4 ? 0 : late.rounded(.down) - 1
            XCTAssertEqual(h.count, 48, "\(late)")
            XCTAssertEqual(h.last?.start, newest.addingTimeInterval(end * 3600), "\(late)")
            XCTAssertEqual(h.first?.start, newest.addingTimeInterval((end - 47) * 3600), "\(late)")
            XCTAssertTrue(h.filter { $0.start > newest }.allSatisfy { $0.genMwh == nil }, "\(late)")
        }
        XCTAssertTrue(hours(60).allSatisfy { $0.genMwh == nil })
    }

    func testParsesSWPAPage() throws {
        let page = String(decoding: try fixture("swpa_thu", "htm"), as: UTF8.self)
        let s = try SWPAClient.parse(page: page, code: "NFD")
        XCTAssertEqual(s.date, "2026-12-10")
        XCTAssertEqual(s.mw.count, 24)
        XCTAssertEqual(s.mw.compactMap { $0 }.reduce(0, +), 200)
        XCTAssertEqual(try SWPAClient.parse(page: page, code: "GFD").mw.compactMap { $0 }.reduce(0, +), 0)
    }

    /// Upcoming days are keyed by the date printed on each page, so a stale page can never pose as a later day.
    func testParsesAllProjectsWithPageDate() throws {
        let page = String(decoding: try fixture("swpa_thu", "htm"), as: UTF8.self)
        let p = try SWPAClient.parseAll(page: page)
        XCTAssertEqual(p.date, "2026-12-10")
        XCTAssertEqual(p.columns["NFD"]?.compactMap { $0 }.reduce(0, +), 200)
        XCTAssertEqual(p.columns["GFD"]?.count, 24)
        XCTAssertTrue(p.columns.values.allSatisfy { $0.count == 24 })
        // One value that can't be read, and the page is not used: what was read before stays.
        let row = try XCTUnwrap(page.range(of: #"\n *12( +\d+)+"#, options: .regularExpression))
        let bad = page.replacingCharacters(in: row, with: page[row].replacingOccurrences(of: #"\d+$"#, with: "--", options: .regularExpression))
        XCTAssertNotEqual(bad, page)
        XCTAssertThrowsError(try SWPAClient.parseAll(page: bad))
    }

    func testDecodesFlyReport() throws {
        let json = """
        {"season": "Winter", "summary": "Cold, clear water.",
         "low_water": [{"name": "Zebra Midge", "size": "16-18", "note": "black", "src": "orvis"}],
         "generation": [{"name": "San Juan Worm", "size": "12-14", "src": "orvis"}],
         "spin": [{"name": "Marabou jig", "size": "1/16-1/8 oz", "src": "agfc"}],
         "sources": [{"id": "general", "name": "Common patterns", "url": null, "date": null}],
         "regulations_note": "Check AGFC regulations.", "updated": "2026-12-10",
         "top": [{"name": "Zebra Midge #16-18", "note": "black"}]}
        """
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let r = try d.decode(FlyReport.self, from: Data(json.utf8))
        XCTAssertEqual(r.lowWater?.first?.label, "Zebra Midge #16-18")
        XCTAssertEqual(r.spin?.first?.label, "Marabou jig 1/16-1/8 oz")
        XCTAssertNil(r.sources?.first?.url)
        XCTAssertEqual(r.top?.count, 1)
        // A feed with no fly fields still decodes (fixture predates them).
        let feed = try FeedCheck.parse(fixture("greers_ferry", "json"))
        XCTAssertNil(feed.flyReport)
    }

    func testNextGenerationWindow() throws {
        var feed = try FeedCheck.parse(fixture("greers_ferry", "json"), id: "greers_ferry")
        let day = try XCTUnwrap(feed.schedule.first)
        let earlyMorning = try XCTUnwrap(Dates.calendar.date(bySettingHour: 0, minute: 30, second: 0,
                                                       of: try XCTUnwrap(Dates.day.date(from: day.date))))
        feed.schedule[0].checked = nil
        let read = [day.date: earlyMorning]
        // A newer SWPA page running 2pm-5pm wins over the feed and forecast.
        var live = [Int?](repeating: 0, count: 24)
        for h in 14...17 { live[h] = 90 }
        let n = feed.withSchedule([day.date: live], checked: read).nextGeneration(now: earlyMorning)
        XCTAssertEqual(n.window, .init(date: day.date, startHour: 14, endHour: 17, scheduled: true, units: 2, probability: nil))
        XCTAssertEqual(n.summary(now: earlyMorning), "Today 2pm–6pm · 2 units")
        // Low output under half a unit is not a generation window.
        var trickle = [Int?](repeating: 8, count: 24)
        for h in 20...21 { trickle[h] = 45 }
        XCTAssertEqual(feed.withSchedule([day.date: trickle], checked: read).nextGeneration(now: earlyMorning).window?.startHour, 20)
        // An hour the page didn't give stays unknown; a page with no readable hour changes nothing.
        live[3] = nil
        XCTAssertTrue(feed.withSchedule([day.date: live], checked: read).dayHours(day.date)[3].unknown)
        XCTAssertEqual(feed.withSchedule([day.date: Array(repeating: nil, count: 24)], checked: read).scheduledMw(day.date), feed.scheduledMw(day.date))
    }

    func testDecodesRiverReport() throws {
        let json = """
        {"checked_at": "2026-12-10T13:50:00+00:00", "items": [
          {"source": "Orvis fishing report", "reporter": "Rouse Fly Fishing", "date": "2026-12-03",
           "url": "https://example.com/o", "flies": [{"name": "Sow Bug", "color": "tan", "size": "14-16"},
                                                     {"name": "egg patterns", "color": "variety", "size": null}]},
          {"source": "AGFC weekly fishing report", "url": "https://example.com/a",
           "entries": [{"reporter": "Guide", "date": "2026-11-12", "flies_and_lures": ["midge"], "generation_mentioned": true}],
           "regulation_note": "Keep two trout."},
          {"source": "Flys & Guides quick reports", "url": "https://example.com/f",
           "posts": [{"title": "December report", "url": "https://example.com/d"}]}]}
        """
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let r = try d.decode(RiverReport.self, from: Data(json.utf8))
        XCTAssertEqual(r.items?.count, 3)
        XCTAssertEqual(r.items?[0].flies?.map(\.label), ["Sow Bug (tan) #14-16", "egg patterns"])
        XCTAssertEqual(r.items?[1].entries?.first?.generationMentioned, true)
        XCTAssertEqual(r.items?[1].regulationNote, "Keep two trout.")
        XCTAssertEqual(r.items?[2].posts?.first?.title, "December report")
        XCTAssertEqual(r.newest?.reporter, "Rouse Fly Fishing")
    }

    func testDecodesRegulationsAndResearch() throws {
        let json = """
        {"regulations": {"updated": "2026-12-10", "source_url": "https://example.com/r",
           "sections": [{"name": "Youth area", "area": "Below the dam", "youth": true, "rules": ["Under 16 only"]}]},
         "research": {"updated": "2026-12-10",
           "surveys": [{"title": "Electrofishing", "org": "AGFC", "date": "2026-05",
                        "counts": [{"species": "Brown trout", "value": 42, "unit": "per hour"}]}],
           "studies": [{"title": "Trout movement", "org": "UAPB", "findings": ["Fish move with generation"]}]}}
        """
        struct Wrap: Decodable { let regulations: Regulations?; let research: Research? }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let w = try d.decode(Wrap.self, from: Data(json.utf8))
        XCTAssertEqual(w.regulations?.sections?.first?.youth, true)
        XCTAssertEqual(w.regulations?.sourceUrl, "https://example.com/r")
        XCTAssertEqual(w.research?.surveys?.first?.counts?.first?.valueLabel, "42 per hour")
        XCTAssertEqual(w.research?.studies?.first?.findings?.count, 1)
    }

    func testDecodesFishingFile() throws {
        // Built from data/regulations/norfork.json + data/research/norfork.json (the shape of fishing/<dam>.json).
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let f = try d.decode(FishingInfo.self, from: fixture("fishing_norfork", "json"))
        XCTAssertEqual(f.dam.id, "norfork")
        XCTAssertFalse(f.regulations?.sections?.isEmpty ?? true)
        XCTAssertTrue(f.regulations?.sections?.contains { $0.youth == true } ?? false)
        XCTAssertNotNil(f.research?.disclaimer)
        XCTAssertEqual(SurveyCount(species: "x", value: 193753, unit: "fish", note: nil).valueLabel, "193,753 fish")
    }

    func testBundledRiverMaps() throws {
        for id in Rivers.fishingIds {
            let m = try XCTUnwrap(RiverMap.load(id), id)
            XCTAssertGreaterThan(m.riverLine.count, 50, id)
            XCTAssertFalse(m.lake.isEmpty, id)
            XCTAssertFalse(m.points.isEmpty, id)
            XCTAssertFalse(m.areas.isEmpty, id)
            XCTAssertFalse(m.officialMap?.isEmpty ?? true, id)
            // Points run downstream in order and sit inside the map frame.
            XCTAssertEqual(m.points.map(\.mile), m.points.map(\.mile).sorted(), id)
            for p in m.points {
                XCTAssert(p.longitude >= m.mapBbox[0] && p.longitude <= m.mapBbox[2] && p.latitude >= m.mapBbox[1] && p.latitude <= m.mapBbox[3], "\(id) \(p.name)")
            }
        }
        XCTAssertTrue(RiverMap.load("greers_ferry")!.points.contains { $0.type == "youth" && $0.name == "Collins Creek" })
        XCTAssertTrue(RiverMap.load("norfork")!.points.contains { $0.type == "youth" })
        XCTAssertTrue(RiverMap.load("bull_shoals")!.points.contains { $0.type == "youth" })
    }

    func testBundledGuides() throws {
        for id in ["greers_ferry", "bull_shoals", "norfork"] {
            let d = try XCTUnwrap(GuideDirectory.bundled(id), id)
            XCTAssertFalse(d.entries.isEmpty, id)
            for e in d.entries {
                XCTAssertTrue(e.rivers.contains(id), e.name)
                XCTAssertTrue(["guide", "shop", "lodge"].contains(e.kind), e.name)
                XCTAssertNotNil((e.website ?? e.facebook).flatMap(URL.init(string:)), e.name) // some only have a Facebook page
                XCTAssertNotNil(e.verified, "says whether the business agreed to its listing: \(e.name)")
            }
        }
        XCTAssertEqual(GuideDirectory.bundled("beaver")?.entries.count, 5)
        // Only a business that said yes to its listing is shown as Verified.
        XCTAssertEqual(GuideDirectory.bundled("beaver")?.entries.filter { $0.verified == true }.count, 2)
    }

    func testBundledLakeOutlinesAreSmall() throws {
        for id in ["greers_ferry", "bull_shoals", "norfork", "beaver"] {
            let m = try XCTUnwrap(RiverMap.load(id))
            let ring = try XCTUnwrap(m.lakeOutline?.first, id)
            XCTAssertGreaterThan(ring.count, 20, id)
            XCTAssertLessThan(ring.count, 1000, id)
        }
    }

    /// Corps posts generation for the newest hour before the release: the total is only worked out when both the turbine
    /// and spillway figures are in, and an older block never replaces a newer one.
    func testCorpsLiveOutOfStep() throws {
        let feed = try FeedCheck.parse(fixture("greers_ferry", "json"), id: "greers_ferry")
        let noon = Date(timeIntervalSince1970: 1_800_000_000), eleven = noon.addingTimeInterval(-3600)
        func build(spill: [Date: Double], out: [Date: Double]) throws -> Current {
            try XCTUnwrap(CorpsLive.build(dam: feed.dam, gen: [eleven: 8.4, noon: 8.5], plant: [eleven: 766, noon: 752],
                                          spill: spill, out: out, elev: [noon: 651.37], tail: [noon: 450.78]))
        }
        // Generation and turbine flow posted through noon, total only through 11:00, no spillway: total unknown, never 752.
        let c = try build(spill: [:], out: [eleven: 766])
        XCTAssertNil(c.releaseCfs)
        XCTAssertEqual(c.turbineCfs, 752)
        XCTAssertEqual(c.hourStart, Dates.iso.string(from: eleven))
        XCTAssertEqual(c.liveFromCorps, true)
        let both = try build(spill: [noon: 100], out: [:])
        XCTAssertEqual(both.releaseCfs, 852)
        XCTAssertEqual(both.releaseSource, "calculated")
        XCTAssertEqual(try build(spill: [noon: 100], out: [noon: 900]).releaseSource, "reported")
        // Each level's age is judged by the clock, not by the reading beside it: 3 hours for the tailwater, a day for the lake.
        func levels(hoursLater h: Double) throws -> DamFeed.Levels {
            var f = feed
            f.current = try XCTUnwrap(CorpsLive.build(dam: feed.dam, gen: [noon: 8.5], plant: [:], spill: [:], out: [:], elev: [eleven: 460.1], tail: [eleven: 450.78]))
            return f.levels(now: eleven.addingTimeInterval(h * 3600))
        }
        XCTAssertEqual(try levels(hoursLater: 3).tailwater, 450.78)
        XCTAssertEqual(try levels(hoursLater: 3).lakeNote, "")
        XCTAssertNil(try levels(hoursLater: 3.1).tailwater)
        XCTAssertTrue(try levels(hoursLater: 3.1).lakeNote.hasPrefix("Data delayed · measured"))
        XCTAssertEqual(try levels(hoursLater: 24).lake, 460.1)
        XCTAssertNil(try levels(hoursLater: 24.1).lake)
        XCTAssertNil(try levels(hoursLater: 24.1).vsFull)
        // A newer Corps reading doesn't bring an older level with it.
        var newer = feed
        newer.current.lastLake = 470; newer.current.lakeAt = Dates.iso.string(from: noon.addingTimeInterval(3600))
        newer.current.lastTailwater = 260; newer.current.tailwaterAt = Dates.iso.string(from: eleven)
        let mixed = CorpsLive.merged(newer, live: c).current
        XCTAssertEqual([mixed.genMwh, mixed.lastLake, mixed.lastTailwater], [8.5, 470, 450.78])
        // A lake level alone says nothing about generation, so the feed's generation is kept and only the level is taken.
        let bare = try XCTUnwrap(CorpsLive.build(dam: feed.dam, gen: [:], plant: [:], spill: [:], out: [:],
                                                elev: [noon: 651.37], tail: [:]))
        let level = CorpsLive.merged(feed, live: bare).current
        XCTAssertNil(level.liveFromCorps)
        XCTAssertEqual(level.levelsFromCorps, true)
        XCTAssertEqual([level.genMwh, level.lastLake, level.lastTailwater], [feed.current.genMwh, 651.37, feed.current.lastTailwater])
        XCTAssertEqual(level.hourStart, feed.current.hourStart)
        // Newer: swapped in.
        XCTAssertEqual(CorpsLive.merged(feed, live: c).current.liveFromCorps, true)
        // Not newer than the feed's hour: kept.
        let old = Current(hourStart: "2000-01-01T00:00:00Z", genMwh: 1, unitsEquiv: 0.1, turbineCfs: 1, spillCfs: 0, releaseCfs: 1,
                      lastLake: nil, lakeAt: nil, lastTailwater: nil, tailwaterAt: nil, lastLakeVsFull: nil, liveFromCorps: true)
        XCTAssertNil(CorpsLive.merged(feed, live: old).current.liveFromCorps)
        // Fresh generation doesn't keep an old lake or tailwater from being asked for, and only news about what is old counts.
        let before = Dates.now
        defer { Dates.now = before }
        Dates.now = { noon.addingTimeInterval(3600) }
        func held(lake: Double, tail: Double) -> DamFeed {
            var f = feed
            f.current = c
            f.current.lastLake = 650
            f.current.lakeAt = Dates.iso.string(from: noon.addingTimeInterval(-lake * 3600))
            f.current.tailwaterAt = Dates.iso.string(from: noon.addingTimeInterval(-tail * 3600))
            return f
        }
        XCTAssertFalse(CorpsLive.needed(held(lake: 1, tail: 1)))
        XCTAssertTrue(CorpsLive.needed(held(lake: 3, tail: 1)))
        XCTAssertTrue(CorpsLive.needed(held(lake: 1, tail: 3)))
        XCTAssertTrue(CorpsLive.helps(bare, held(lake: 3, tail: 1)))
        XCTAssertFalse(CorpsLive.helps(bare, held(lake: 1, tail: 3)))
        // The tailwater alone is an answer too, when generation and lake could not be read.
        let tailOnly = try XCTUnwrap(CorpsLive.build(dam: feed.dam, gen: [:], plant: [:], spill: [:], out: [:], elev: [:], tail: [noon: 451.5]))
        XCTAssertTrue(CorpsLive.helps(tailOnly, held(lake: 1, tail: 3)))
        let tail = CorpsLive.merged(held(lake: 1, tail: 3), live: tailOnly).current
        XCTAssertEqual([tail.genMwh, tail.lastLake, tail.lastTailwater], [8.5, 650, 451.5])
        XCTAssertEqual(tail.levelsFromCorps, true)
        XCTAssertNil(CorpsLive.build(dam: feed.dam, gen: [:], plant: [:], spill: [:], out: [:], elev: [:], tail: [:]))
        // The new level goes beside the generation that is there.
        let beside = CorpsLive.merged(held(lake: 3, tail: 1), live: bare).current
        XCTAssertEqual([beside.genMwh, beside.lastLake, beside.lastTailwater], [8.5, 651.37, 450.78])
    }

    /// A dam whose hours the Corps stamps late (issue 80): the feed says by how much, and a reading taken straight from the Corps is
    /// moved by that. Levels are not. Without the setting, or with a wrong one, nothing moves.
    func testCorpsStampedLate() throws {
        let noon = Date(timeIntervalSince1970: 1_800_000_000), text = try XCTUnwrap(String(data: fixture("greers_ferry", "json"), encoding: .utf8))
        func start(_ setting: String) throws -> Current {
            let changed = text.replacingOccurrences(of: #""swpa_code":"GFD""#, with: #""swpa_code":"GFD"\#(setting)"#)
            if !setting.isEmpty { XCTAssertNotEqual(changed, text) }
            let dam = try FeedCheck.parse(Data(changed.utf8), id: "greers_ferry").dam
            return try XCTUnwrap(CorpsLive.build(dam: dam, gen: [noon: 8.5], plant: [noon: 752], spill: [noon: 0], out: [noon: 760], elev: [noon: 460], tail: [noon: 450]))
        }
        func hour(_ back: Double) -> String { Dates.iso.string(from: noon.addingTimeInterval(-back * 3600)) }
        let moved = try start(#","gen_lag_hours":1"#)
        XCTAssertEqual(moved.hourStart, hour(2))
        XCTAssertEqual([moved.genMwh, moved.turbineCfs, moved.releaseCfs], [8.5, 752, 760])
        XCTAssertEqual([moved.lakeAt, moved.tailwaterAt], [hour(0), hour(0)])
        for none in ["", #","gen_lag_hours":0"#, #","gen_lag_hours":-1"#, #","gen_lag_hours":1.5"#, #","gen_lag_hours":"1""#, #","gen_lag_hours":null"#] {
            XCTAssertEqual(try start(none).hourStart, hour(1), none)
        }
    }

    /// The forecast's own score is said from 70 scored calls on, and never from half a record.
    func testForecastRecord() {
        func words(calls: Double?, right: Double? = 91) -> String? { ForecastRecord(since: "2026-12-01", calls: calls, right: right, yesterdayRight: 80).inWords }
        XCTAssertEqual(words(calls: 100), "Since Dec 1, 2026, the forecasts shown here were right on 91% of 100 calls, one to seven days ahead. \"Same as yesterday\" would have been right on 80%.")
        XCTAssertNil(words(calls: 69))
        XCTAssertNil(words(calls: nil))
        XCTAssertNil(words(calls: 100, right: nil))
    }

    /// The forecast bars for VoiceOver.
    func testEveryForecastHourIsSaid() {
        func words(_ p: [Double?], _ units: [Double?] = []) -> String {
            ForecastDay(date: "2026-12-29", pGenerate: 0.5, expectedMwh: nil, hourlyP: p, likelyUnits: units).inWords
        }
        XCTAssertEqual(words((0..<24).map { $0 < 20 ? 0.03 : $0 < 23 ? 0.62 : nil }),
                       "Hourly forecast: 3% chance of generation 12am–8pm; 62% chance of generation 8pm–11pm; no forecast 11pm–12am.")
        XCTAssertEqual(words(Array(repeating: 0.5, count: 24), (0..<24).map { $0 == 0 ? 0 : $0 == 1 ? 1 : 2 }),
                       "Hourly forecast: 0 unit-equivalents predicted, 50% chance of generation 12am–1am; 1 unit-equivalent predicted, 50% chance of generation 1am–2am; "
                       + "2 unit-equivalents predicted, 50% chance of generation 2am–12am.")
        // No units with a high chance is not "no generation".
        XCTAssertEqual(words(Array(repeating: 0.9, count: 24), Array(repeating: 0, count: 24)),
                       "Hourly forecast: 0 unit-equivalents predicted, 90% chance of generation all day.")
    }

    /// The headline of a day without expected hours never denies a real chance.
    func testNoHoursKeepsTheChance() {
        func says(_ day: Double?, _ hours: Double?) -> String {
            ForecastDay(date: "2026-12-29", pGenerate: day, expectedMwh: nil, hourlyP: Array(repeating: hours, count: 24), likelyUnits: Array(repeating: 0, count: 24)).noHours
        }
        XCTAssertEqual(says(0.49, 0.2), "No particular hours predicted. Chance of generation: 49%")
        XCTAssertEqual(says(0.05, 0.3), "No particular hours predicted. Chance of generation: 5% (highest hour 30%)")
        XCTAssertEqual(says(0.04, 0.02), "No particular hours predicted. Chance of generation: 4%")
        XCTAssertEqual(says(0.004, nil), "No particular hours predicted. Chance of generation: under 1%")
        XCTAssertEqual(says(nil, 0.3), "No particular hours predicted. Highest hourly chance: 30%")
        XCTAssertEqual(says(nil, nil), "No particular hours predicted")
    }

    /// USGS readings: damage is left out, and an answer with nothing newer than what is held is no answer.
    func testGaugeAnswers() throws {
        XCTAssertEqual(["NaN", "inf", "-inf", "1e400", "1e300", "5,000", "", "0", "-0.4", "153000"].map { Double($0).map(GaugeSeries.sane) ?? false },
                       [false, false, false, false, false, false, false, true, true, true])
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func series(_ param: String, _ minutes: Double) -> GaugeSeries { GaugeSeries(site: "07076000", siteName: "", param: param, points: [(t.addingTimeInterval(minutes * 60), 1)]) }
        let held = [series("00060", 0), series("00010", 0)]
        XCTAssertTrue(USGSClient.isNews(held, after: nil))
        XCTAssertFalse(USGSClient.isNews(held, after: held))
        XCTAssertFalse(USGSClient.isNews([series("00060", -15)], after: held))
        XCTAssertFalse(USGSClient.isNews([], after: nil))
        XCTAssertTrue(USGSClient.isNews([series("00060", 0), series("00010", 15)], after: held))
        XCTAssertTrue(USGSClient.isNews([series("00065", 0)], after: held))
        for (raw, want) in [("55.4", 55.4), ("1e300", nil), ("null", nil)] as [(String, Double?)] {
            XCTAssertEqual(try JSONDecoder().decode(NWSValue.self, from: Data(#"{"value": \#(raw)}"#.utf8)).value, want, raw)
        }
    }
}
