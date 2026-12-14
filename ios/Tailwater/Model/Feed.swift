import Foundation

// Mirrors docs/data/<dam>.json written by backend/collect.py (schema 1).

struct FeedIndex: Codable {
    let generatedAt: String
    let dams: [DamSummary]
    let troutWaters: [TroutWater]?
}

struct DamSummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let river: String
}

struct DamFeed: Codable {
    let schema: Int
    let generatedAt: String
    let dam: DamInfo
    var current: Current   // var: CorpsLive may swap in live readings when the feed is stale
    let schedule: [ScheduleDay]
    let forecast: [ForecastDay]
    let forecastMeta: ForecastMeta?
    let usaceReleaseForecast: [CorpsRelease]?
    let rainForecast: [RainDay]
    let hourly: Table
    let sources: [String: String]
    let flies: [FlyTop]?
    let flyReport: FlyReport?
    let riverReport: RiverReport?
    let regulations: Regulations?
    let research: Research?
}

struct DamInfo: Codable {
    let id: String
    let name: String
    let river: String
    let swpaCode: String
    let units: Int
    let unitMw: Double
    let unitCfs: Double
    let topConservationFt: Double?
    let topFloodFt: Double?
    let lat: Double
    let lon: Double
}

struct Current: Codable {
    let hourStart: String?
    let genMwh: Double?
    let unitsEquiv: Double?
    let turbineCfs: Double?
    let spillCfs: Double?
    let releaseCfs: Double?
    let lakeFt: Double?
    let lakeAt: String?
    let tailwaterFt: Double?
    let lakeVsTopConservationFt: Double?
    /// true when these readings came straight from the Corps because our feed was behind (never in the feed).
    var liveFromCorps: Bool? = nil
}

struct ScheduleDay: Codable, Identifiable {
    var id: String { date }
    let date: String            // yyyy-MM-dd, Central time
    let weekday: String
    let scheduledMw: [Int]      // 24 values; index h = h:00-(h+1):00 (SWPA "hour ending" h+1)
    let scheduledMwh: Int
    let actualMwh: [Double?]    // 24 values from USACE, nil = not reported yet
    let versions: Int
    let fetchedAt: String
}

struct ForecastDay: Codable, Identifiable {
    var id: String { date }
    let date: String
    let lead: Int
    let pGenerate: Double
    let expectedMwh: Double
    let hourlyP: [Double]
    // Unit forecast (optional until each dam's model has retrained).
    let likelyUnits: [Int]?
    let expectedUnits: [Double]?
    let unitHours: Int?
    let genHours: Int?
    let unitHoursByLevel: [UnitLevelHours]?
    let genWindow: ForecastGenWindow?
}

struct UnitLevelHours: Codable, Hashable {
    let units: Int
    let hours: Double
}

struct ForecastGenWindow: Codable, Hashable {
    let startHour: Int
    let endHour: Int      // exclusive
    let maxUnits: Int
    let contiguous: Bool?
}

/// The Corps' own published daily release forecast (not ours).
struct CorpsRelease: Codable, Identifiable {
    var id: String { date }
    let date: String
    let releaseCfs: Double?
    let approxUnitHours: Double?
}

struct UnitScores: Codable {
    let unitHoursMae: Double?
    let genHoursMae: Double?
    let peakUnitsExact: Double?
    let hourUnitsExact: Double?
    let hourUnitsWithin1: Double?
}

struct UnitsLead: Codable {
    let forecast: UnitScores?
    let yesterday: UnitScores?
    let last7: UnitScores?
}

struct UnitsBacktest: Codable {
    let byLead: [String: UnitsLead]?
}

struct ForecastMeta: Codable {
    let trainedThrough: String
    let backtest: Backtest?
    let unitsMethod: String?
}

struct Backtest: Codable {
    let testPeriod: String
    let daysScored: Int
    let dayAccuracy: Double
    let dayAccuracyAlwaysYes: Double
    let dayAuc: Double
    let hourAuc: Double
    let mwhMae: Double
    let mwhMean: Double
    let calibration: [CalibrationBin]
    let units: UnitsBacktest?
}

struct CalibrationBin: Codable, Identifiable {
    var id: String { bin }
    let bin: String
    let n: Int
    let predicted: Double
    let observed: Double
}

struct RainDay: Codable, Identifiable {
    var id: String { date }
    let date: String
    let rainIn: Double
    let pop: Int
}

/// Column table: columns + rows of mixed values (strings, numbers, null).
struct Table: Codable {
    let columns: [String]
    let rows: [[Cell]]
}

enum Cell: Codable, Hashable {
    case number(Double), text(String), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else { self = .text(try c.decode(String.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let d): try c.encode(d)
        case .text(let s): try c.encode(s)
        case .null: try c.encodeNil()
        }
    }

    var double: Double? { if case .number(let d) = self { return d }; return nil }
    var string: String? {
        switch self {
        case .text(let s): return s
        case .number(let d): return d == d.rounded() ? String(Int(d)) : String(d)
        case .null: return nil
        }
    }
}

struct History: Codable {
    let dam: String
    let columns: [String]
    let rows: [[Cell]]   // [date, lake_ft, gen_mwh]
}

/// One hourly observation, decoded from DamFeed.hourly.
struct HourObs: Identifiable {
    var id: Date { start }
    let start: Date
    let genMwh: Double?
    let turbineCfs: Double?
    let spillCfs: Double?
    let releaseCfs: Double?
    let lakeFt: Double?
    let tailwaterFt: Double?
}

extension DamFeed {
    var hours: [HourObs] {
        hourly.rows.compactMap { r in
            guard r.count >= 7, let s = r[0].string, let t = Dates.iso.date(from: s) else { return nil }
            return HourObs(start: t, genMwh: r[1].double, turbineCfs: r[2].double, spillCfs: r[3].double,
                           releaseCfs: r[4].double, lakeFt: r[5].double, tailwaterFt: r[6].double)
        }
    }
}

enum Dates {
    static let central = TimeZone(identifier: "America/Chicago")!
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = central
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = central
        return c
    }()
    static func hourLabel(_ h: Int) -> String {
        switch h {
        case 0: return "12am"
        case 12: return "12pm"
        case 1..<12: return "\(h)am"
        default: return "\(h - 12)pm"
        }
    }
    static func todayString() -> String { day.string(from: Date()) }
    static func currentHour() -> Int { calendar.component(.hour, from: Date()) }
}
