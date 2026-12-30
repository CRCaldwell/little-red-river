import Foundation
import Observation

enum Config {
    /// Where the data feed lives (backend/collect.py output). The ONLY place the address appears: iPhone, iPad,
    /// Mac, Apple TV, Watch and the complication all read it. To move to your own domain, change this one line,
    /// e.g. https://data.arkansastailwaters.com/ (keep the trailing slash).
    static let feedBase = URL(string: "https://data.arkansastailwaters.com/data/")!
    static let userAgent = "Tailwater-iOS (github.com/CRCaldwell/little-red-river)"
}

/// Downloads of the feed, the Corps and SWPA. The same as URLSession.shared, except in the simulator tests: watchOS doesn't
/// allow the URLProtocol that answers for the other apps there, so the simulated answer is given here.
enum Download {
    static func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if DEBUG
        if let url = request.url, let answer = SimulatedFeed.answer(url) { return answer }
        #endif
        return try await URLSession.shared.data(for: request)
    }
}

/// swpa.json: every SWPA page the server holds, {date: {project code: [24 MW]}}, and when each was last seen on SWPA's site.
struct SWPAFeed: Decodable {
    let generatedAt: String
    let pages: [String: [String: [Int?]]]
    let checkedAt: [String: String]?

    /// A check later than the file itself never happened.
    func checks(upTo made: Date) -> [String: Date] { (checkedAt ?? [:]).compactMapValues(Dates.time).filter { $0.value <= made } }
}

enum LoadState: Equatable {
    case idle, loading, loaded, failed(String)
}

@MainActor
@Observable
final class FeedStore {
    var index: FeedIndex?
    /// Checked feeds (FeedCheck), with any newer SWPA pages and Corps readings already in them.
    var feeds: [String: DamFeed] = [:]
    /// Rivers we have tried to load, so a screen can tell "still loading" from "unavailable".
    private(set) var attempted: Set<String> = []
    /// The time every screen shows ages and "next" for. Moves on each minute, with or without a signal, so a reading
    /// keeps getting older while the app stays open.
    private(set) var now = Dates.now()
    func tick() { now = Dates.now() }
    var histories: [String: History] = [:]
    /// All seven SWPA weekday pages read on the device, keyed by the date printed on each page, then project code.
    /// Lets the Schedule tab show tomorrow (and the weekend) as soon as SWPA posts it, even before our feed catches up.
    var livePages: [String: [String: [Int?]]] = [:]
    /// When each date's page was last read from SWPA, by our server or by this device.
    private var livePagesChecked: [String: Date] = [:]
    private var livePagesAt: Date?
    /// Keeps this device from asking the Corps and SWPA too often itself.
    @ObservationIgnored private let asks = DirectAsk()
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

    static let clockInterval: Duration = .seconds(60)

    /// `wait` returns once a minute; a test passes its own to move the clock without waiting.
    private func startClock(_ wait: @escaping @MainActor () async -> Void) {
        Task { [weak self] in
            while true {
                await wait()
                guard let self else { return }
                self.tick()
            }
        }
    }

    /// Refresh only if the last successful refresh is older than `maxAge` seconds.
    func refreshIfStale(_ maxAge: TimeInterval) async {
        tick()
        if (lastRefresh ?? .distantPast).timeIntervalSinceNow < -maxAge { await refreshAll() }
    }

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    /// Where the files of the feed are saved. The app always uses the default; a test passes a folder of its own, because the app it
    /// runs in saves its own downloads in the default one.
    let cacheDir: URL

    init(cacheDir: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed", isDirectory: true),
         everyMinute wait: @escaping @MainActor () async -> Void = { try? await Task.sleep(for: FeedStore.clockInterval) }) {
        self.cacheDir = cacheDir
        #if DEBUG
        SimulatedFeed.start()
        #endif
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        if let i: FeedIndex = loadCached("index.json") { index = i.withEveryDam }
        startClock(wait)
    }

    func refreshAll() async {
        defer { refreshCount += 1; tick() }
        state = .loading
        do {
            let i: FeedIndex = try await fetch("index.json")
            index = i.withEveryDam
            var updated = false
            for d in i.withEveryDam.dams { if await refresh(dam: d.id) { updated = true } }
            await loadMapsIfStale()
            // The list of rivers alone is not an update: the cards would be old under "checked just now".
            guard updated else { state = .failed("Showing saved data. The river readings did not load."); return }
            state = .loaded
            lastRefresh = Date()
        } catch {
            if let i = index {
                // Feed unreachable: still load each river's saved copy, today's SWPA schedule and, if the saved
                // readings are old, live Corps readings, so the app keeps working while our server is down.
                for d in i.dams { await refresh(dam: d.id) }
                state = .failed("Showing saved data. \(error.localizedDescription)")
            } else {
                attempted.formUnion(Rivers.fishingIds)
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Whether the river's file came from the server.
    @discardableResult
    func refresh(dam id: String) async -> Bool {
        defer { attempted.insert(id); tick() }
        let name = "\(id).json"
        if feeds[id] == nil, let data = cachedData(name), let f = try? FeedCheck.parse(data, id: id) { feeds[id] = withPages(f) }
        let new = try? await fetch(name) { try FeedCheck.parse($0, id: id) }
        if let new { show(new, id) }
        // If our feed's reading is missing or over 3 hours old, read current conditions straight from the Corps. Another refresh may
        // have finished meanwhile, so they are put into the feed that is here when they arrive.
        if let f = feeds[id], let live = await CorpsLive.fresher(than: f, asks: asks), let f = feeds[id] { feeds[id] = CorpsLive.merged(f, live: live) }
        if feeds[id] != nil { await refreshLivePages() }
        if let f = feeds[id] { feeds[id] = withPages(f) }
        return new != nil
    }

    /// Puts a downloaded feed on the screens, unless a newer one is there already. Readings that came straight from the Corps stay
    /// until the feed has caught up with them.
    private func show(_ f: DamFeed, _ id: String) {
        let old = feeds[id]
        if let old, !FeedWhole.notOlder(f.generatedAt.flatMap(Dates.time), old.generatedAt.flatMap(Dates.time)) { return }
        let held = old?.current, live = held?.liveFromCorps == true || held?.levelsFromCorps == true
        feeds[id] = withPages(live ? CorpsLive.merged(f, live: held!) : f)
    }

    /// The feed with the newest SWPA pages in its schedule, so every screen and every rule reads the same one.
    private func withPages(_ f: DamFeed) -> DamFeed {
        guard let code = f.dam.swpaCode else { return f }
        return f.withSchedule(livePages.compactMapValues { $0[code] }, checked: livePagesChecked)
    }

    /// Reads SWPA's seven pages at most once every few minutes, shared by every river (one page holds all dams).
    private func refreshLivePages() async {
        if let at = livePagesAt, at.timeIntervalSinceNow > -240 { return }
        // First choice: our server's copy of every SWPA page (swpa.json, rebuilt every 30 min). Thousands of phones
        // then cost SWPA nothing. Only when that copy is over 45 minutes old do we read energy.gov ourselves.
        if let f: SWPAFeed = try? await fetch("swpa.json"),
           let at = ISO8601DateFormatter().date(from: f.generatedAt), at.timeIntervalSinceNow > -45 * 60 {
            livePagesAt = Date()
            addPages(f.pages, checked: f.checks(upTo: at))
            return
        }
        #if os(watchOS)
        // The Watch only shows today: one page, not seven.
        let which = [SWPAClient.days[Dates.calendar.component(.weekday, from: Date()) - 1]]
        #else
        let which = SWPAClient.days
        #endif
        livePagesAt = Date()
        // Pages that say what we already have only confirm it: they are kept, with the time of this read, but the wait grows.
        let held = livePages
        var pages: [String: [String: [Int?]]]?
        _ = await asks.ask("swpa") { () async throws -> Bool? in
            let read = try await SWPAClient.allPages(which)
            pages = read
            return read.contains { held[$0.key] != $0.value } ? true : nil
        }
        guard let pages else { return }
        let read = Dates.now()
        addPages(pages, checked: pages.mapValues { _ in read })
    }

    /// Keeps what we already had for any page that is not in `pages`, or that was read more recently, with the time of that
    /// read. Drops dates more than two weeks old.
    func addPages(_ pages: [String: [String: [Int?]]], checked: [String: Date]) {
        let cutoff = Dates.day.string(from: Dates.calendar.date(byAdding: .day, value: -14, to: Dates.now()) ?? Dates.now())
        for (date, page) in pages where date >= cutoff {
            if let held = livePages[date], !Set(held.keys).isSubset(of: page.keys) { continue } // a page that lost a dam is damaged
            if livePages[date] != nil, let have = livePagesChecked[date], checked[date].map({ $0 < have }) ?? true { continue }
            livePages[date] = page
            livePagesChecked[date] = checked[date]
        }
        livePages = livePages.filter { $0.key >= cutoff }
        livePagesChecked = livePagesChecked.filter { $0.key >= cutoff }
    }

    /// Whether the fishing files were asked for, so that rules that are still missing are not "loading" for ever.
    private(set) var fishingAsked = false

    func loadFishing() async {
        defer { fishingAsked = true }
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
            if inUse[name] == nil, let cached: GuideDirectory = loadCached(name) { guides[id] = cached }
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
            guard let result = try? await Download.data(for: req),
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
        if histories[id] == nil, let cached: History = loadCached("\(id)_history.json") { histories[id] = cached }
        if let h: History = try? await fetch("\(id)_history.json") { histories[id] = h }
    }

    // MARK: - networking + cache

    private func fetch<T: Decodable>(_ name: String) async throws -> T {
        try await fetch(name) { try decoder.decode(T.self, from: $0) }
    }

    /// When the file now in use was made, by its name; nil inside when it doesn't say. It also counts when that file could not be saved.
    @ObservationIgnored private var inUse: [String: Date?] = [:]

    /// Saves the file only if it is whole, so a broken download never replaces a good copy, and neither does an older one: the newer
    /// saved copy is returned instead. A damaged one counts as a failed update; with nothing saved yet, what it still holds is
    /// returned but not saved (except of SWPA's pages, which SWPA itself can then give).
    private func fetch<T>(_ name: String, _ read: (Data) throws -> T) async throws -> T {
        var req = URLRequest(url: Config.feedBase.appendingPathComponent(name))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(Config.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await Download.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        guard FeedWhole.ours(name, data) else { throw URLError(.cannotParseResponse) }
        let value = try read(data), saved = FeedWhole.save(name, data, to: cacheDir.appendingPathComponent(name))
        if saved == nil, cachedData(name) != nil || name == "swpa.json" { throw URLError(.cannotParseResponse) }
        // An answer older than the one in use, or without a time, is no news: the screen keeps what it has.
        let kept = saved ?? data, made = FeedWhole.made(kept)
        if let shown = inUse[name], !FeedWhole.notOlder(made, shown) { throw URLError(.cannotParseResponse) }
        inUse.updateValue(made, forKey: name)
        return kept == data ? value : (try? read(kept)) ?? value
    }

    private func loadCached<T: Decodable>(_ name: String) -> T? {
        guard let data = cachedData(name), let value = try? decoder.decode(T.self, from: data) else { return nil }
        let made = FeedWhole.made(data)
        if inUse[name].map({ FeedWhole.notOlder(made, $0) }) ?? true { inUse.updateValue(made, forKey: name) }
        return value
    }

    private func cachedData(_ name: String) -> Data? { try? Data(contentsOf: cacheDir.appendingPathComponent(name)) }
}
