import Foundation

/// When a device may ask an agency (the Corps, SWPA, USGS, the National Weather Service) itself, after our own feed fell short.
/// One phone asking is nothing. Every phone asking the same questions every few minutes, on the day our server is down, could slow the
/// agency's site for everybody. So after a question there is a wait: 10 minutes, twice as long after each attempt that brought nothing
/// new, at most an hour, and up to a quarter more by chance, so that phones that started together don't stay together.
final class DirectAsk: @unchecked Sendable {
    static let first: TimeInterval = 600, longest: TimeInterval = 3600

    private let lock = NSLock()
    /// For each question: not before `until`, and how many attempts in a row brought nothing.
    private var asked: [String: (until: Date, fruitless: Int)] = [:]
    private let chance: @Sendable () -> Double

    /// `chance` gives 0...1; a test passes its own.
    init(chance: @escaping @Sendable () -> Double = { .random(in: 0...1) }) { self.chance = chance }

    /// The answer, or nil when it isn't time to ask yet, or when there was nothing new (`question` then returns nil or throws).
    /// `wait` = the shortest wait before the next attempt. Without a signal nobody was asked, so that attempt doesn't count.
    func ask<V>(_ key: String, wait: TimeInterval = first, _ question: () async throws -> V?) async -> V? {
        guard begin(key) else { return nil }
        do {
            let answer = try await question()
            ended(key, wait, fruitful: answer != nil)
            return answer
        } catch {
            if Self.neverAsked(error) { forget(key) } else { ended(key, wait, fruitful: false) }
            return nil
        }
    }

    /// The phone had no signal, or the screen that asked was closed.
    private static func neverAsked(_ e: Error) -> Bool {
        if e is CancellationError { return true }
        guard let code = (e as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cancelled].contains(code)
    }

    /// Whether it is time. If so, nobody else asks the same until this attempt has ended. A time further off than any wait means that
    /// the device's clock was moved back.
    private func begin(_ key: String) -> Bool {
        lock.withLock {
            let now = Dates.now(), before = asked[key], held = now.addingTimeInterval(Self.longest * 1.25)
            if let u = before?.until, u > now, u <= held { return false }
            asked[key] = (held, before?.fruitless ?? 0)
            return true
        }
    }

    private func ended(_ key: String, _ wait: TimeInterval, fruitful: Bool) {
        lock.withLock {
            let n = fruitful ? 0 : (asked[key]?.fruitless ?? 0) + 1
            let next = min(Self.longest, wait * pow(2, Double(max(0, min(n, 10) - 1)))) * (1 + chance() / 4)
            asked[key] = (Dates.now().addingTimeInterval(next), n)
        }
    }

    private func forget(_ key: String) { lock.withLock { asked[key] = nil } }
}
