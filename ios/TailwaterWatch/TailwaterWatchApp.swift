import SwiftUI
import WidgetKit
import WatchKit

@main
struct TailwaterWatchApp: App {
    @State private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    init() { RiverSync.shared.activate() }

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environment(store)
                .task { await refresh() }
                // Tapping a river's complication opens that river.
                .onOpenURL { url in
                    if url.scheme == "tailwater", url.host == "river", let id = url.pathComponents.last,
                       WatchRiver.store(id) {
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
                .onChange(of: phase) { _, p in
                    if p == .active, (store.lastRefresh ?? .distantPast).timeIntervalSinceNow < -300 {
                        Task { await refresh() }
                    }
                    if p == .background { Self.scheduleRefresh() }
                }
        }
        // Background refresh about every 30 minutes (watchOS picks the time); also reloads the complication.
        .backgroundTask(.appRefresh(Self.refreshId)) {
            await refresh()
            Self.scheduleRefresh()
        }
    }

    static let refreshId = "com.crcaldwell.Tailwater.watch.refresh"

    static func scheduleRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: Date(timeIntervalSinceNow: 30 * 60),
                                                         userInfo: refreshId as NSString) { _ in }
    }

    private func refresh() async {
        await store.refreshAll()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

enum WatchTheme {
    static let water = Color(red: 0.30, green: 0.62, blue: 0.86)
    static let gen = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let calm = Color(red: 0.35, green: 0.75, blue: 0.50)
}
