import XCTest
@testable import Tailwater

final class TailwaterTests: XCTestCase {
    private func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
        return try Data(contentsOf: url)
    }

    func testDecodesFeed() throws {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let feed = try d.decode(DamFeed.self, from: fixture("greers_ferry", "json"))
        XCTAssertEqual(feed.dam.swpaCode, "GFD")
        XCTAssertEqual(feed.forecast.count, 7)
        XCTAssertEqual(feed.forecast[0].hourlyP.count, 24)
        XCTAssertFalse(feed.hours.isEmpty)
        XCTAssertNotNil(feed.forecastMeta?.backtest?.dayAccuracy)
    }

    func testParsesSWPAPage() throws {
        let page = String(decoding: try fixture("swpa_thu", "htm"), as: UTF8.self)
        let s = try SWPAClient.parse(page: page, code: "NFD")
        XCTAssertEqual(s.date, "2026-12-10")
        XCTAssertEqual(s.mw.count, 24)
        XCTAssertEqual(s.mw.reduce(0, +), 200)
        XCTAssertEqual(try SWPAClient.parse(page: page, code: "GFD").mw.reduce(0, +), 0)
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
        let feed = try d.decode(DamFeed.self, from: fixture("greers_ferry", "json"))
        XCTAssertNil(feed.flyReport)
    }

    func testNextGenerationWindow() throws {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let feed = try d.decode(DamFeed.self, from: fixture("greers_ferry", "json"))
        let day = try XCTUnwrap(feed.schedule.first)
        let earlyMorning = try XCTUnwrap(Dates.calendar.date(bySettingHour: 0, minute: 30, second: 0,
                                                       of: try XCTUnwrap(Dates.day.date(from: day.date))))
        // A live schedule running 2pm-5pm wins over the feed and forecast.
        var live = Array(repeating: 0, count: 24)
        for h in 14...17 { live[h] = 90 }
        let w = try XCTUnwrap(feed.nextGeneration(now: earlyMorning, liveToday: live))
        XCTAssertEqual(w, GenWindow(date: day.date, startHour: 14, endHour: 17, scheduled: true, probability: nil))
        XCTAssertEqual(w.hoursLabel, "2pm–6pm")
        XCTAssertEqual(w.dayLabel(now: earlyMorning), "Today")
        // Without it, any result must not be in the past.
        if let n = feed.nextGeneration(now: earlyMorning) { XCTAssertGreaterThanOrEqual(n.date, day.date) }
    }
}
