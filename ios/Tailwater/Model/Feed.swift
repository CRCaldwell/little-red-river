import Foundation

// Mirrors docs/data/<dam>.json written by backend/collect.py (schema 1).

struct FeedIndex: Codable {
    let generatedAt: String
    let dams: [DamSummary]
    let troutWaters: [TroutWater]?

    /// A damaged list could leave a river out without a word: the four with a feed are always there.
    var withEveryDam: FeedIndex {
        let missing = Rivers.fishingIds.filter { id in !dams.contains { $0.id == id } }.compactMap { id in
            FeedCheck.identity[id].map { DamSummary(id: id, name: $0["name"] ?? id, river: $0["river"] ?? id) }
        }
        return FeedIndex(generatedAt: generatedAt, dams: dams + missing, troutWaters: troutWaters)
    }
}

struct DamSummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let river: String
}

/// One river's feed. Always made by FeedCheck.parse, which cleans the file first: nil means "unknown", never zero.
struct DamFeed: Codable {
    let generatedAt: String?
    let dam: DamInfo
    var current: Current   // var: CorpsLive may swap in live readings when the feed is stale
    var schedule: [ScheduleDay]   // var: SWPA pages read by the app may be newer than the feed
    let forecast: [ForecastDay]
    let forecastMeta: ForecastMeta?
    let usaceReleaseForecast: [CorpsRelease]?
    let rainForecast: [RainDay]?
    let hourly: Table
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
    let swpaCode: String?
    let units: Double?
    let unitMw: Double?
    let unitCfs: Double?
    let topConservationFt: Double?
    let topFloodFt: Double?
    let lat: Double?
    let lon: Double?
    /// How many hours late the Corps stamps this dam's hourly generation and flows (issue 80); nil means on time. The feed's own hours
    /// are already right, so only readings taken straight from the Corps are moved.
    var genLagHours: Double? = nil

    /// "of 2", or empty when the feed doesn't say.
    var unitsText: String { units.map { "of \(Dates.whole($0))" } ?? "" }
    /// All units at full load, MWh per hour.
    var fullLoad: Double? { units.flatMap { u in unitMw.map { u * $0 } } }
}

struct Current: Codable {
    let hourStart: String?
    let genMwh: Double?
    let unitsEquiv: Double?
    let turbineCfs: Double?
    let spillCfs: Double?
    let releaseCfs: Double?
    /// "reported" (the Corps' own total), "calculated" (turbine + spillway), or nil when there is no total or an older feed didn't say.
    var releaseSource: String? = nil
    // The last levels known and when each was measured. Screens never show these: they ask DamFeed.levels(), which looks at the clock.
    var lastLake: Double?
    var lakeAt: String?
    var lastTailwater: Double?
    var tailwaterAt: String?
    var lastLakeVsFull: Double?
    /// true when these readings came straight from the Corps because our feed was behind (never in the feed).
    var liveFromCorps: Bool? = nil
    /// true when a lake or tailwater level came straight from the Corps, whether or not the generation did (never in the feed).
    var levelsFromCorps: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case hourStart, genMwh, unitsEquiv, turbineCfs, spillCfs, releaseCfs, releaseSource, lakeAt, tailwaterAt, liveFromCorps, levelsFromCorps
        case lastLake = "lakeFt", lastTailwater = "tailwaterFt", lastLakeVsFull = "lakeVsTopConservationFt"
    }
}

struct ScheduleDay: Codable, Identifiable {
    var id: String { date }
    let date: String            // yyyy-MM-dd, Central time
    var scheduledMw: [Double?]  // 24 values; index h = h:00-(h+1):00 (SWPA "hour ending" h+1); nil = SWPA's page didn't give that hour
    let actualMwh: [Double?]    // 24 values from USACE, nil = not reported yet
    let versions: Int?
    /// When SWPA's page last showed this schedule (set by FeedCheck, or when this device read the page). Nil = unknown.
    var checked: String?

    /// True when SWPA has given at least one hour of this day.
    var isPosted: Bool { scheduledMw.contains { $0 != nil } }
    var hasHoles: Bool { scheduledMw.contains { $0 == nil } }
    var totalMwh: Double { scheduledMw.compactMap { $0 }.reduce(0, +) }
}

struct ForecastDay: Codable, Identifiable {
    var id: String { date }
    let date: String
    let pGenerate: Double?
    let expectedMwh: Double?
    let hourlyP: [Double?]       // 24 values, nil = unknown
    // Unit forecast (nil hours until each dam's model has retrained).
    let likelyUnits: [Double?]   // 24 values, nil = unknown
    /// "schedule" when the day starts from SWPA's posted schedule, "model" when it is our own estimate, nil in an older feed.
    var basis: String? = nil
    var fromSchedule: Bool { basis == "schedule" }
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
    var record: ForecastRecord? = nil
}

/// The forecasts as they were given, scored after the fact.
struct ForecastRecord: Codable {
    let since: String?
    let calls: Double?
    let right: Double?
    let yesterdayRight: Double?

    /// Nil until there are enough calls to mean something (web: recordLine).
    var inWords: String? {
        guard let since, let day = Dates.day.date(from: since), let calls, calls >= 70, let right, let yesterdayRight else { return nil }
        return "Since \(day.formatted(Dates.style.month(.abbreviated).day().year())), the forecasts shown here were right on \(Dates.percent(right / calls)) of \(Dates.whole(calls)) calls, one to seven days ahead. \"Same as yesterday\" would have been right on \(Dates.percent(yesterdayRight / calls))."
    }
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
    var genMwh: Double?
    var turbineCfs: Double?
    var spillCfs: Double?
    var releaseCfs: Double?
    var lakeFt: Double?
    var tailwaterFt: Double?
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
    /// The clock everything reads, so tests can set the time.
    static var now: () -> Date = { Date() }
    private static let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static func time(_ s: String) -> Date? { iso.date(from: s) ?? isoFraction.date(from: s) }

    static func hourLabel(_ h0: Int) -> String {
        let h = ((h0 % 24) + 24) % 24
        switch h {
        case 0: return "12am"
        case 12: return "noon"
        case 1..<12: return "\(h)am"
        default: return "\(h - 12)pm"
        }
    }
    static func hour(_ t: Date) -> Int { calendar.component(.hour, from: t) }
    static func add(_ days: Int, to t: Date) -> String { day.string(from: calendar.date(byAdding: .day, value: days, to: t) ?? t) }
    /// The day after a "yyyy-MM-dd" day.
    static func dayAfter(_ date: String) -> String { day.date(from: date).map { add(1, to: $0) } ?? date }
    static func todayString() -> String { day.string(from: now()) }
    static func currentHour() -> Int { hour(now()) }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = central
        f.dateFormat = pattern
        return f
    }
    /// For printing the feed's days and hours. Plain `.dateTime` uses the phone's time zone, where midnight in Arkansas can still
    /// be the day before.
    static let style = Date.FormatStyle(timeZone: central)
    private static let weekdayDate = formatter("EEE, MMM d"), monthDay = formatter("MMM d"), clockTime = formatter("h:mm a")

    /// "Today", "Tomorrow", "Yesterday" or "Tue, Dec 29".
    static func dayLabel(_ date: String, now: Date = Dates.now()) -> String {
        if date == add(0, to: now) { return "Today" }
        if date == add(1, to: now) { return "Tomorrow" }
        if date == add(-1, to: now) { return "Yesterday" }
        return day.date(from: date).map { weekdayDate.string(from: $0) } ?? date
    }
    /// "4:00 PM", "noon", or "Dec 21, 4:00 PM" when it wasn't today. Always Central time, like the river.
    static func clock(_ t: Date, now: Date = Dates.now()) -> String {
        let at = clockTime.string(from: t), said = at == "12:00 PM" ? "noon" : at == "12:00 AM" ? "midnight" : at
        return day.string(from: t) == day.string(from: now) ? said : "\(monthDay.string(from: t)), \(said)"
    }
    /// "Dec 20"
    static func shortDay(_ t: Date) -> String { monthDay.string(from: t) }
    static func percent(_ p: Double) -> String { "\(Int((p * 100).rounded()))%" }
    /// 2,903
    static func whole(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: v)) ?? String(Int(v.rounded()))
    }
}
