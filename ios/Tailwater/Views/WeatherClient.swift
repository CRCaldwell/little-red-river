import Foundation

// National Weather Service data for a dam site (api.weather.gov: free, no key, no tracking).
// The app asks NWS directly; nothing about the user is sent beyond the dam's own coordinates.

struct NWSPoint: Decodable {
    struct Props: Decodable {
        let forecast: String
        let forecastHourly: String
        let observationStations: String
        let radarStation: String?
    }
    let properties: Props
}

struct NWSStations: Decodable {
    struct Feature: Decodable {
        struct Geo: Decodable { let coordinates: [Double] }
        struct Props: Decodable { let stationIdentifier: String; let name: String }
        let geometry: Geo
        let properties: Props
    }
    let features: [Feature]
}

struct NWSValue: Decodable, Equatable {
    let value: Double?

    private enum CodingKeys: CodingKey { case value }

    /// A number that no weather can have is damage, and would stop the app when it rounds it.
    init(from d: Decoder) throws {
        value = try d.container(keyedBy: CodingKeys.self).decodeIfPresent(Double.self, forKey: .value).flatMap { abs($0) < 1_000_000 ? $0 : nil }
    }
}

struct NWSObservation: Decodable {
    struct Props: Decodable {
        let station: String?
        let timestamp: String
        let textDescription: String?
        let temperature: NWSValue
        let windSpeed: NWSValue
        let windGust: NWSValue
        let windDirection: NWSValue
        let relativeHumidity: NWSValue
        let barometricPressure: NWSValue
    }
    let properties: Props
}

struct NWSPeriod: Decodable, Identifiable, Equatable {
    var id: Int { number }
    let number: Int
    let name: String
    let startTime: String
    let isDaytime: Bool
    let temperature: Int
    let windSpeed: String
    let windDirection: String
    let shortForecast: String
    let detailedForecast: String?
    let probabilityOfPrecipitation: NWSValue?
}

struct NWSForecast: Decodable {
    struct Props: Decodable { let periods: [NWSPeriod] }
    let properties: Props
}

struct NWSAlert: Codable, Identifiable {
    struct Props: Codable {
        let id: String
        let event: String
        let headline: String?
        let severity: String?
        let description: String?
        let instruction: String?
        let ends: String?
        let expires: String?
    }
    var id: String { properties.id }
    let properties: Props
}

struct NWSAlerts: Decodable { let features: [NWSAlert] }

/// NWS warnings for a place. `current` = the National Weather Service answered; otherwise `list` holds the last warnings
/// seen that have not ended, and `at` is when they were seen.
struct WeatherAlerts {
    var current = false
    let at: Date
    var list: [NWSAlert] = []

    fileprivate struct Saved: Codable { let at: Date, list: [NWSAlert] }
}

/// Current conditions from the nearest reporting station, plus the NWS gridpoint forecast for the dam.
struct DamWeather {
    var stationName: String
    var stationId: String
    var stationMiles: Double
    var observedAt: Date?
    var description: String?
    var tempF: Double?
    var windMph: Double?
    var gustMph: Double?
    var windFrom: Double?
    var humidity: Double?
    var pressureInHg: Double?
    let hourly: [NWSPeriod]
    let daily: [NWSPeriod]
    let radarStation: String
    /// When our server built this report, or when this device asked the National Weather Service.
    let made: Date
}

extension DamWeather {
    func with(observationOf o: DamWeather) -> DamWeather {
        var w = self
        (w.stationName, w.stationId, w.stationMiles, w.observedAt, w.description) = (o.stationName, o.stationId, o.stationMiles, o.observedAt, o.description)
        (w.tempF, w.windMph, w.gustMph, w.windFrom, w.humidity, w.pressureInHg) = (o.tempF, o.windMph, o.gustMph, o.windFrom, o.humidity, o.pressureInHg)
        return w
    }

    /// What is still ahead of the forecast.
    func hours(now: Date) -> [NWSPeriod] { ForecastAge(made, now: now).gone ? [] : hourly.ahead(1, now: now) }
    func days(now: Date) -> [NWSPeriod] { ForecastAge(made, now: now).gone ? [] : daily.ahead(12, now: now) }
}

extension [NWSPeriod] {
    /// The hours or days of a forecast that aren't over yet, because a report can be old. One ends where the next begins; the last
    /// one lasts `hours`.
    func ahead(_ hours: Double, now: Date) -> [NWSPeriod] {
        enumerated().filter { i, p in
            let next = i + 1 < count ? Dates.time(self[i + 1].startTime) : nil
            return (next ?? Dates.time(p.startTime)?.addingTimeInterval(hours * 3600)).map { $0 > now } ?? false
        }.map(\.element)
    }
}

enum WeatherClient {
    private static let agent = "Tailwater/0.1 (github.com/CRCaldwell/little-red-river)"
    private static let reports = NewestAnswer<DamWeather>()
    private static let asks = DirectAsk()
    private static let alertAnswers = NewestAnswer<WeatherAlerts>()

    private static func get<T: Decodable>(_ url: String) async throws -> T {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u, timeoutInterval: 20)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Miles between two lon/lat pairs.
    static func miles(_ a: [Double], _ b: [Double]) -> Double {
        let r = 3958.8, p = Double.pi / 180
        let dLat = (b[1] - a[1]) * p, dLon = (b[0] - a[0]) * p
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a[1] * p) * cos(b[1] * p) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, h.squareRoot()))
    }

    static func weather(at c: [Double], key: String) async throws -> DamWeather {
        if let w = reports.recent(key, 600) { return w }
        // First choice: our server's copy (weather/<river>.json, fetched from NWS once per collector run for
        // everyone). Asking NWS ourselves is the fallback when that copy is missing or over 75 minutes old.
        if let w = await fromFeed(key: key) { return reports.keep(key, w, made: w.made) }
        if let w = await asks.ask(key, { try await direct(c, key) }) ?? reports.recent(key, .infinity) { return w }
        throw URLError(.badServerResponse)
    }

    /// The National Weather Service itself.
    private static func direct(_ c: [Double], _ key: String) async throws -> DamWeather? {
        let asked = Dates.now()
        let lat = String(format: "%.4f", c[1]), lon = String(format: "%.4f", c[0])
        let point: NWSPoint = try await get("https://api.weather.gov/points/\(lat),\(lon)")
        async let hourly: NWSForecast = get(point.properties.forecastHourly)
        async let daily: NWSForecast = get(point.properties.forecast)
        let stations: NWSStations = try await get(point.properties.observationStations)
        // Nearest station that has reported in the last two hours.
        let ranked = stations.features.sorted { miles(c, $0.geometry.coordinates) < miles(c, $1.geometry.coordinates) }
        var chosen: (NWSStations.Feature, NWSObservation)?
        for f in ranked.prefix(4) {
            if let o: NWSObservation = try? await get("https://api.weather.gov/stations/\(f.properties.stationIdentifier)/observations/latest"),
               o.properties.station.map({ $0.hasSuffix("/" + f.properties.stationIdentifier) }) ?? true,
               let t = Dates.iso.date(from: o.properties.timestamp) ?? ISO8601DateFormatter().date(from: o.properties.timestamp),
               t.timeIntervalSinceNow > -7200, o.properties.temperature.value != nil {
                chosen = (f, o); break
            }
        }
        let h = try await hourly, d = try await daily
        // A report without a forecast is no answer: the last good one stays.
        guard !h.properties.periods.isEmpty, !d.properties.periods.isEmpty else { throw URLError(.zeroByteResource) }
        let o = chosen?.1.properties
        let w = DamWeather(
            stationName: chosen?.0.properties.name ?? "No nearby station reporting",
            stationId: chosen?.0.properties.stationIdentifier ?? "",
            stationMiles: chosen.map { miles(c, $0.0.geometry.coordinates) } ?? 0,
            observedAt: o.flatMap { Dates.time($0.timestamp) },
            description: o?.textDescription,
            tempF: o?.temperature.value.map { $0 * 9 / 5 + 32 },
            windMph: o?.windSpeed.value.map { $0 * 0.621371 },
            gustMph: o?.windGust.value.map { $0 * 0.621371 },
            windFrom: o?.windDirection.value,
            humidity: o?.relativeHumidity.value,
            pressureInHg: o?.barometricPressure.value.map { $0 / 3386.39 },
            hourly: Array(h.properties.periods.prefix(24)),
            daily: Array(d.properties.periods.prefix(14)),
            radarStation: point.properties.radarStation ?? "KLZK",
            made: asked)
        let held = reports.recent(key, .infinity)
        // No station answered: the last observation stays, with its own time.
        let all = reports.join(key, w, made: asked) { held, new in new.observedAt == nil && held?.observedAt != nil ? new.with(observationOf: held!) : new } ?? w
        return isNews(all, after: held) ? all : nil
    }

    /// Whether a report says anything that the one held here didn't. One that doesn't is no answer, so that the wait before the next
    /// question grows.
    static func isNews(_ new: DamWeather, after held: DamWeather?) -> Bool {
        guard let held else { return true }
        return new.observedAt != held.observedAt || new.hourly != held.hourly || new.daily != held.daily
    }

    /// weather/<id>.json from our feed (backend/weather.py): the same NWS pieces, already chosen and trimmed.
    private struct FeedWeather: Decodable {
        struct Station: Decodable { let id: String; let name: String; let miles: Double }
        let generated_at: String
        let station: Station?
        let observation: NWSObservation.Props?
        let hourly: [NWSPeriod]
        let daily: [NWSPeriod]
        let radar_station: String?
    }

    private static func fromFeed(key: String) async -> DamWeather? {
        let path = "weather/\(key).json"
        var r = URLRequest(url: Config.feedBase.appendingPathComponent(path), timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              // Saved by the same rule as the rest of the feed: when an older report arrives, the newer saved one is used.
              let kept = FeedWhole.save(path, data, to: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed/\(path)")),
              let f = try? JSONDecoder().decode(FeedWeather.self, from: kept),
              let built = Dates.time(f.generated_at), Dates.now().timeIntervalSince(built) < 75 * 60,
              !f.hourly.isEmpty, !f.daily.isEmpty else { return nil }
        let o = f.observation
        return DamWeather(
            stationName: f.station?.name ?? "No nearby station reporting",
            stationId: f.station?.id ?? "",
            stationMiles: f.station?.miles ?? 0,
            observedAt: o.flatMap { Dates.time($0.timestamp) },
            description: o?.textDescription,
            tempF: o?.temperature.value.map { $0 * 9 / 5 + 32 },
            windMph: o?.windSpeed.value.map { $0 * 0.621371 },
            gustMph: o?.windGust.value.map { $0 * 0.621371 },
            windFrom: o?.windDirection.value,
            humidity: o?.relativeHumidity.value,
            pressureInHg: o?.barometricPressure.value.map { $0 / 3386.39 },
            hourly: Array(f.hourly.prefix(24)),
            daily: Array(f.daily.prefix(14)),
            radarStation: f.radar_station ?? "KLZK",
            made: built)
    }

    /// Only a complete, readable answer counts as an answer. A failed check never reads as "no warnings".
    static func alerts(at c: [Double]) async -> WeatherAlerts {
        let point = String(format: "%.4f,%.4f", c[1], c[0]), now = Dates.now()
        if let a = alertAnswers.recent(point, 540) { return a }
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("alerts_\(point).json")
        if let answer: NWSAlerts = try? await get("https://api.weather.gov/alerts/active?point=\(point)"),
           answer.features.allSatisfy({ !$0.properties.event.trimmingCharacters(in: .whitespaces).isEmpty }) {
            // `now` is when the question was asked: the answer to an earlier question never replaces that to a later one.
            let a = WeatherAlerts(current: true, at: now, list: answer.features)
            return alertAnswers.keep(point, a, made: now) { try? JSONEncoder().encode(WeatherAlerts.Saved(at: now, list: a.list)).write(to: file, options: .atomic) }
        }
        if let a = alertAnswers.recent(point, 540) { return a } // another check succeeded meanwhile
        guard let data = try? Data(contentsOf: file), let seen = try? JSONDecoder().decode(WeatherAlerts.Saved.self, from: data),
              seen.at <= now.addingTimeInterval(5 * 60) else { return WeatherAlerts(at: now) }
        // A saved warning is kept until its own end time; one without an end time, for a day.
        return WeatherAlerts(at: seen.at, list: seen.list.filter { ($0.properties.ends.flatMap(Dates.time) ?? seen.at.addingTimeInterval(86400)) > now })
    }

    /// Compass point for a wind direction in degrees ("from").
    static func compass(_ deg: Double) -> String {
        let pts = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return pts[Int((deg / 22.5).rounded()) % 16]
    }
}
