import Foundation
#if os(iOS) || os(watchOS)
import WatchConnectivity
#endif
#if os(watchOS)
import WidgetKit
#endif

/// Which river the Apple Watch app shows, and keeping it in step with the river last opened on the iPhone.
///
/// The watch remembers its own choice (UserDefaults). When the iPhone opens a river it sends that river to the
/// watch; whichever choice is newer wins, so picking a river on the watch afterwards still sticks.
enum WatchRiver {
    static let key = "watch.damId"
    static let stampKey = "watch.damId.at"
    static let defaultId = "greers_ferry"
    static let ids = ["greers_ferry", "bull_shoals", "norfork", "beaver"]

    /// Short names that fit a watch title and complication.
    static func title(_ id: String) -> String {
        switch id {
        case "greers_ferry": "Little Red"
        case "bull_shoals": "White River"
        case "norfork": "Norfork"
        case "beaver": "Beaver"
        default: id
        }
    }

    static func damName(_ id: String) -> String {
        switch id {
        case "greers_ferry": "Greers Ferry Dam"
        case "bull_shoals": "Bull Shoals Dam"
        case "norfork": "Norfork Dam"
        case "beaver": "Beaver Dam"
        default: id
        }
    }

    /// Records a choice if it is newer than the one stored. Returns true when it changed the river.
    @discardableResult
    static func store(_ id: String, at time: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        guard ids.contains(id) else { return false }
        let last = defaults.double(forKey: stampKey)
        guard time.timeIntervalSince1970 >= last else { return false }
        defaults.set(time.timeIntervalSince1970, forKey: stampKey)
        let changed = defaults.string(forKey: key) != id
        if changed { defaults.set(id, forKey: key) }
        return changed
    }
}

#if os(iOS) || os(watchOS)
/// Sends the iPhone's open river to the watch (iPhone) and applies it on arrival (watch).
final class RiverSync: NSObject, WCSessionDelegate {
    static let shared = RiverSync()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    #if os(iOS)
    /// The river opened before the session finished activating, sent once it has.
    private var pending: [String: Any]?

    /// Called when a river screen opens on the iPhone.
    func phoneOpened(_ damId: String) {
        guard WatchRiver.ids.contains(damId), WCSession.isSupported() else { return }
        let context: [String: Any] = ["damId": damId, "at": Date().timeIntervalSince1970]
        let s = WCSession.default
        guard s.activationState == .activated else { pending = context; return }
        send(context, s)
    }

    private func send(_ context: [String: Any], _ s: WCSession) {
        guard s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(context)
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        #if os(watchOS)
        apply(session.receivedApplicationContext)
        #else
        DispatchQueue.main.async {
            if let p = self.pending { self.pending = nil; self.send(p, session) }
        }
        #endif
    }

    #if os(watchOS)
    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        apply(context)
    }

    private func apply(_ context: [String: Any]) {
        guard let id = context["damId"] as? String, let at = context["at"] as? Double else { return }
        DispatchQueue.main.async {
            if WatchRiver.store(id, at: Date(timeIntervalSince1970: at)) {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
    #endif
}
#endif
