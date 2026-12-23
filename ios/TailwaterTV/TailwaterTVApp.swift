import SwiftUI
import UIKit

@main
struct TailwaterTVApp: App {
    @State private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RiverDisplayView()
                .environment(store)
                .preferredColorScheme(.dark)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }   // always-on river display
                .onChange(of: phase) { _, p in
                    if p == .active {
                        UIApplication.shared.isIdleTimerDisabled = true
                        Task { await store.refreshIfStale(240) }
                    }
                }
                .task {
                    // refresh every 5 minutes for as long as the display is up
                    while !Task.isCancelled {
                        await store.refreshAll()
                        try? await Task.sleep(for: .seconds(300))
                    }
                }
        }
    }
}
