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
        Server.folder = folder
        URLProtocol.registerClass(Server.self)
    }

    private final class Server: URLProtocol {
        nonisolated(unsafe) static var folder: URL?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let url = request.url!, base = Config.feedBase.absoluteString
            // Only the feed's own files are in the folder; the Corps, SWPA and every other site are out of reach.
            let name = url.absoluteString.hasPrefix(base) ? String(url.absoluteString.dropFirst(base.count)) : nil
            let data = name.flatMap { n in Self.folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(n)) } }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data ?? Data())
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
}
#endif
