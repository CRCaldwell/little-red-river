import Foundation
import Observation

enum Config {
    /// Where the GitHub Pages feed lives (backend/collect.py output).
    static let feedBase = URL(string: "https://crcaldwell.github.io/little-red-river/data/")!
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
    var state: LoadState = .idle
    var lastRefresh: Date?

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
        state = .loading
        do {
            let i: FeedIndex = try await fetch("index.json")
            index = i
            for d in i.dams { await refresh(dam: d.id) }
            state = .loaded
            lastRefresh = Date()
        } catch {
            if index != nil {
                state = .failed("Showing saved data. \(error.localizedDescription)")
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func refresh(dam id: String) async {
        if feeds[id] == nil, let cached: DamFeed = loadCached("\(id).json") { feeds[id] = cached }
        if let f: DamFeed = try? await fetch("\(id).json") { feeds[id] = f }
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

    func rawJSON(dam id: String) -> String {
        guard let data = try? Data(contentsOf: cacheDir.appendingPathComponent("\(id).json")),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: pretty, encoding: .utf8) else { return "No data saved yet." }
        return s
    }
}
