import Foundation
import Observation

enum Config {
    /// Where the data feed lives (backend/collect.py output). The ONLY place the address appears: iPhone, iPad,
    /// Mac, Apple TV, Watch and the complication all read it. To move to your own domain, change this one line,
    /// e.g. https://data.arkansastailwaters.com/ (keep the trailing slash).
    static let feedBase = URL(string: "https://data.arkansastailwaters.com/data/")!
    static let userAgent = "Tailwater-iOS (github.com/CRCaldwell/little-red-river)"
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
    /// Regulations + research per river (all four tailwaters), from fishing/<id>.json.
    var guides: [String: GuideDirectory] = [:]
    var fishing: [String: FishingInfo] = [:]
    /// Ouachita and Spring River: name, subtitle and season (from fishing/<id>.json).
    var troutWaters: [String: TroutWater] = [:]
    var state: LoadState = .idle
    var lastRefresh: Date?
    /// Bumps after every refresh attempt so live panels (USGS gauges, water temperature) reload on the same timer.
    var refreshCount = 0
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
        if let f = feeds[id], let live = try? await SWPAClient.today(code: f.dam.swpaCode) {
            liveSchedule[id] = live
        }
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

    func loadHistory(dam id: String) async {
        if histories[id] != nil { return }
        if let cached: History = loadCached("\(id)_history.json") { histories[id] = cached }
        if let h: History = try? await fetch("\(id)_history.json") { histories[id] = h }
    }

    /// Schedule for a date, preferring a live SWPA copy fetched by the phone.
    func schedule(dam id: String, date: String) -> [Int]? {
        if let live = liveSchedule[id], live.date == date { return live.mw }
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
