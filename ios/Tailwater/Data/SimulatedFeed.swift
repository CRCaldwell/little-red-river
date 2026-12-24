#if DEBUG
import Foundation

/// For the simulator tests (SimulatorTests) only. None of this is in a release build: Debug builds alone compile it, and
/// the Apple apps workflow checks that the release apps don't contain it.
///
/// Launched with SIMULATED_FEED=<folder>, the app answers every web address from that folder ("not found" when the file
/// isn't there), takes the time from the folder's now.txt, and starts with nothing saved from an earlier run.
enum SimulatedFeed {
    private static var started = false

    static func start() {
        guard !started, let path = ProcessInfo.processInfo.environment["SIMULATED_FEED"] else { return }
        started = true
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("feed"))
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        Dates.now = {
            (try? String(contentsOf: folder.appendingPathComponent("now.txt"), encoding: .utf8)).flatMap(Dates.time) ?? .distantFuture
        }
        Self.folder = folder
        #if !os(watchOS)
        URLProtocol.registerClass(Server.self)
        #endif
    }

    nonisolated(unsafe) private static var folder: URL?

    /// The simulated answer to a request, or nil when the app isn't running on a simulated feed.
    static func answer(_ url: URL) -> (Data, URLResponse)? {
        guard let folder else { return nil }
        // Only the feed's own files are in the folder; the Corps, SWPA and every other site are out of reach.
        let base = Config.feedBase.absoluteString
        let data = url.absoluteString.hasPrefix(base) ? try? Data(contentsOf: folder.appendingPathComponent(String(url.absoluteString.dropFirst(base.count)))) : nil
        return (data ?? Data(), HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }

    #if !os(watchOS)
    private final class Server: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let (data, response) = SimulatedFeed.answer(request.url!) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
    #endif
}
#endif
