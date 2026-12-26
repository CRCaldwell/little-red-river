import Foundation

/// When a device may ask an agency (the Corps, SWPA, USGS, the National Weather Service) itself, after our own feed fell short.
/// One phone asking is nothing. Every phone asking the same questions every few minutes, on the day our server is down, could slow the
/// agency's site for everybody. So after a question there is a wait: 10 minutes, twice as long after each attempt that brought nothing
/// new, at most an hour, and up to a quarter more by chance, so that phones that started together don't stay together.
final class DirectAsk: @unchecked Sendable {
    static let first: TimeInterval = 600, longest: TimeInterval = 3600, weak: TimeInterval = 120

    private let lock = NSLock()
    /// For each question: not before `until`, and how many attempts in a row brought nothing.
    private var asked: [String: (until: Date, fruitless: Int)] = [:]
    private var running: Set<String> = []
    private let chance: @Sendable () -> Double

    /// `chance` gives 0...1; a test passes its own.
    init(chance: @escaping @Sendable () -> Double = { .random(in: 0...1) }) { self.chance = chance }

    /// The answer, or nil when it isn't time to ask yet, or when there was nothing new (`question` then returns nil or throws).
    /// While another screen is asking the same, this waits for that to end and returns nil: the caller then has what that one brought.
    func ask<V>(_ key: String, _ question: () async throws -> V?) async -> V? {
        switch begin(key) {
        case .notYet: return nil
        case .running:
            while !Task.isCancelled, isRunning(key) { try? await Task.sleep(for: .milliseconds(200)) }
            return nil
        case .now: break
        }
        do {
            let answer = try await question()
            ended(key, answer == nil ? .nothing : .answer)
            return answer
        } catch {
            ended(key, Self.outcome(error))
            return nil
        }
    }

    private enum Start { case now, notYet, running }
    private enum Outcome { case answer, nothing, weakSignal, neverAsked }

    /// Without a signal, or when the screen that asked was closed, nobody was asked. A connection that failed or took too long is on a
    /// river mostly the phone's own, so that attempt doesn't count and the next may follow after two minutes.
    private static func outcome(_ e: Error) -> Outcome {
        if e is CancellationError { return .neverAsked }
        switch (e as? URLError)?.code {
        case .notConnectedToInternet?, .dataNotAllowed?, .internationalRoamingOff?, .cancelled?: return .neverAsked
        case .timedOut?, .networkConnectionLost?, .cannotConnectToHost?, .cannotFindHost?, .dnsLookupFailed?: return .weakSignal
        default: return .nothing
        }
    }

    /// A time further off than any wait means that the device's clock was moved back.
    private func begin(_ key: String) -> Start {
        lock.withLock {
            if running.contains(key) { return .running }
            let now = Dates.now()
            if let u = asked[key]?.until, u > now, u <= now.addingTimeInterval(Self.longest * 1.25) { return .notYet }
            running.insert(key)
            return .now
        }
    }

    private func isRunning(_ key: String) -> Bool { lock.withLock { running.contains(key) } }

    private func ended(_ key: String, _ how: Outcome) {
        lock.withLock {
            running.remove(key)
            let before = asked[key]?.fruitless ?? 0
            var n = before, wait = Self.first
            switch how {
            case .answer: n = 0
            case .nothing:
                n = before + 1
                wait = min(Self.longest, Self.first * pow(2, Double(min(before, 10))))
            case .weakSignal: wait = Self.weak
            case .neverAsked: wait = 0
            }
            asked[key] = (Dates.now().addingTimeInterval(wait * (1 + chance() / 4)), n)
        }
    }
}
