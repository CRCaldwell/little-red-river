import SwiftUI
import WidgetKit

@main
struct TailwaterWatchApp: App {
    @State private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WatchHomeView(damId: "greers_ferry")
                .environment(store)
                .task { await refresh() }
                .onChange(of: phase) { _, p in
                    if p == .active, (store.lastRefresh ?? .distantPast).timeIntervalSinceNow < -300 {
                        Task { await refresh() }
                    }
                }
        }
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
