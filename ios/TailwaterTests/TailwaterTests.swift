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
}
