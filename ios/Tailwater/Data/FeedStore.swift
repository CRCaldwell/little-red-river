import Foundation
import Observation

enum Config {
    /// Where the data feed lives (backend/collect.py output). The ONLY place the address appears: iPhone, iPad,
    /// Mac, Apple TV, Watch and the complication all read it. To move to your own domain, change this one line,
    /// e.g. https://data.arkansastailwaters.com/ (keep the trailing slash).
    static let feedBase = URL(string: "https://data.arkansastailwaters.com/data/")!
    static let userAgent = "Tailwater-iOS (github.com/CRCaldwell/little-red-river)"
}

/// swpa.json: every SWPA page the server holds, {date: {project code: [24 MW]}}.
struct SWPAFeed: Decodable {
    let generatedAt: String
    let pages: [String: [String: [Int]]]
}

enum LoadState: Equatable {
    case idle, loading, loaded, failed(String)
}

@MainActor
@Observable
final class FeedStore {
    var index: FeedIndex?
    var feeds: [String: DamFeed] = [:]
    var histories: [String: History] = [:]
    /// Today's schedule fetched straight from SWPA, used when it is newer than the feed's copy.
    var liveSchedule: [String: SWPASchedule] = [:]
    /// All seven SWPA weekday pages read on the device, keyed by the date printed on each page, then project code.
    /// Lets the Schedule tab show tomorrow (and the weekend) as soon as SWPA posts it, even before our feed catches up.
    var livePages: [String: [String: [Int]]] = [:]
    private var livePagesAt: Date?
    /// Regulations + research per river (all four tailwaters), from fishing/<id>.json.
    var guides: [String: GuideDirectory] = [:]
    var fishing: [String: FishingInfo] = [:]
    /// Know before you go (emergency, safety, rise times, camping) per river, from local/<id>.json.
    var local: [String: LocalInfo] = [:]
    /// Ouachita and Spring River: name, subtitle and season (from fishing/<id>.json).
    var troutWaters: [String: TroutWater] = [:]
    var state: LoadState = .idle
    var lastRefresh: Date?
    /// Bumps after every refresh attempt so live panels (USGS gauges, water temperature) reload on the same timer.
    var refreshCount = 0
    /// Bumps after river maps are checked on the server, so open map screens redraw with any new points.
    var mapsVersion = 0
    /// When the server last built the feed (index.json generated_at).
    var feedGeneratedAt: Date? { index.flatMap { Dates.iso.date(from: $0.generatedAt) } }

    /// Refresh only if the last successful refresh is older than `maxAge` seconds.
    func refreshIfStale(_ maxAge: TimeInterval) async {
        if (lastRefresh ?? .distantPast).timeIntervalSinceNow < -maxAge { await refreshAll() }
    }

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private var cacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed", isDirectory: true)
    }

    init() {
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        if let i: FeedIndex = loadCached("index.json") { index = i }
    }

    func refreshAll() async {
        defer { refreshCount += 1 }
        state = .loading
        do {
            let i: FeedIndex = try await fetch("index.json")
            index = i
            for d in i.dams { await refresh(dam: d.id) }
            await loadMapsIfStale()
            state = .loaded
            lastRefresh = Date()
        } catch {
            if let i = index {
                // Feed unreachable: still load each river's saved copy, today's SWPA schedule and, if the saved
                // readings are old, live Corps readings, so the app keeps working while our server is down.
                for d in i.dams { await refresh(dam: d.id) }
                state = .failed("Showing saved data. \(error.localizedDescription)")
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func refresh(dam id: String) async {
        if feeds[id] == nil, let cached: DamFeed = loadCached("\(id).json") { feeds[id] = cached }
        if let f: DamFeed = try? await fetch("\(id).json") { feeds[id] = f }
        // If our feed's readings are over 2 hours old, read current conditions straight from the Corps.
        if let f = feeds[id] { feeds[id] = await CorpsLive.freshen(f) }
        if let f = feeds[id] {
            await refreshLivePages()
            let today = Dates.todayString()
            if let mw = livePages[today]?[f.dam.swpaCode] { liveSchedule[id] = SWPASchedule(date: today, mw: mw) }
        }
    }

    /// Reads SWPA's seven pages at most once every few minutes, shared by every river (one page holds all dams).
    private func refreshLivePages() async {
        if let at = livePagesAt, at.timeIntervalSinceNow > -240 { return }
        // First choice: our server's copy of every SWPA page (swpa.json, rebuilt every 30 min). Thousands of phones
        // then cost SWPA nothing. Only when that copy is over 45 minutes old do we read energy.gov ourselves.
        if let f: SWPAFeed = try? await fetch("swpa.json"),
           let at = ISO8601DateFormatter().date(from: f.generatedAt), at.timeIntervalSinceNow > -45 * 60 {
            livePagesAt = Date()
            let cutoff = Dates.day.string(from: Dates.calendar.date(byAdding: .day, value: -14, to: Date()) ?? Date())
            livePages = livePages.merging(f.pages) { _, new in new }.filter { $0.key >= cutoff }
            return
        }
        #if os(watchOS)
        // The Watch only shows today: one page, not seven.
        let pages = await SWPAClient.allPages([SWPAClient.days[Dates.calendar.component(.weekday, from: Date()) - 1]])
        #else
        let pages = await SWPAClient.allPages()
        #endif
        livePagesAt = Date()
        // Keep what we already had for any page that failed this time; drop dates more than two weeks old.
        let cutoff = Dates.day.string(from: Dates.calendar.date(byAdding: .day, value: -14, to: Date()) ?? Date())
        livePages = livePages.merging(pages) { _, new in new }.filter { $0.key >= cutoff }
    }

    func loadFishing() async {
        for id in Rivers.fishingIds {
            let name = "fishing/\(id).json"
            if fishing[id] == nil, let cached: FishingInfo = loadCached(name) { fishing[id] = cached }
            if let f: FishingInfo = try? await fetch(name) { fishing[id] = f }
        }
        for id in Rivers.troutWaterIds {
            let name = "fishing/\(id).json"
            if troutWaters[id] == nil, let cached: TroutWaterInfo = loadCached(name) { addTroutWater(cached) }
            if let t: TroutWaterInfo = try? await fetch(name) { addTroutWater(t) }
        }
    }

    /// Trout waters share the Regulations and Maps screens, so they also go into `fishing`.
    private func addTroutWater(_ t: TroutWaterInfo) {
        troutWaters[t.water.id] = t.water
        fishing[t.water.id] = FishingInfo(dam: DamSummary(id: t.water.id, name: t.water.name, river: t.water.name),
                                          regulations: t.regulations, research: nil)
    }

    /// Guides & lodges: bundled list first, then the cache, then the feed (newest wins).
    func loadGuides() async {
        for id in Rivers.fishingIds {
            if guides[id] == nil { guides[id] = GuideDirectory.bundled(id) }
            let name = "guides/\(id).json"
            if let cached: GuideDirectory = loadCached(name) { guides[id] = cached }
            if let g: GuideDirectory = try? await fetch(name) { guides[id] = g }
        }
    }

    /// River maps (access points, docks, zones, notes) from the server; RiverMap falls back to the bundled copy.
    /// Not on the Watch, which only draws the bundled outline.
    func loadMapsIfStale() async {
        if let at = mapsCheckedAt, at.timeIntervalSinceNow > -3600 { return }
        await loadMaps()
    }
    private var mapsCheckedAt: Date?

    func loadMaps() async {
        #if !os(watchOS)
        mapsCheckedAt = Date()
        for id in Rivers.fishingIds + Rivers.troutWaterIds {
            var req = URLRequest(url: Config.feedBase.appendingPathComponent("maps/\(id).json"))
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
            guard let result = try? await URLSession.shared.data(for: req),
                  (result.1 as? HTTPURLResponse)?.statusCode == 200 else { continue }
            RiverMap.storeDownloaded(result.0, id: id)
        }
        mapsVersion += 1
        #endif
    }

    func loadLocal() async {
        for id in Rivers.fishingIds + Rivers.troutWaterIds {
            let name = "local/\(id).json"
            if local[id] == nil, let cached: LocalInfo = loadCached(name) { local[id] = cached }
            if let l: LocalInfo = try? await fetch(name) { local[id] = l }
        }
    }

    func loadHistory(dam id: String) async {
        if histories[id] != nil { return }
        if let cached: History = loadCached("\(id)_history.json") { histories[id] = cached }
        if let h: History = try? await fetch("\(id)_history.json") { histories[id] = h }
    }

    /// Schedule for a date, preferring a live SWPA copy fetched by the phone.
    /// Only ever returns a schedule whose SWPA page is dated for `date`; nil means SWPA has not posted that day.
    func schedule(dam id: String, date: String) -> [Int]? {
        if let live = liveSchedule[id], live.date == date { return live.mw }
        if let code = feeds[id]?.dam.swpaCode, let mw = livePages[date]?[code] { return mw }
        return feeds[id]?.schedule.first(where: { $0.date == date })?.scheduledMw
    }

    // MARK: - networking + cache

    private func fetch<T: Decodable>(_ name: String) async throws -> T {
        var req = URLRequest(url: Config.feedBase.appendingPathComponent(name))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let value = try decoder.decode(T.self, from: data)
        let dest = cacheDir.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: dest)
        return value
    }

    private func loadCached<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: cacheDir.appendingPathComponent(name)) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }
}
