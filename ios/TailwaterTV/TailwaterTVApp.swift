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

enum TVTheme {
    static let bg = Color(red: 0.04, green: 0.07, blue: 0.09)
    static let card = Color(red: 0.08, green: 0.11, blue: 0.15)
    static let water = Color(red: 0.30, green: 0.62, blue: 0.86)
    static let gen = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let calm = Color(red: 0.35, green: 0.75, blue: 0.50)
    static let muted = Color.white.opacity(0.55)
    static func risk(_ p: Double?) -> Color {
        guard let p else { return RiverPalette.unknown.opacity(0.4) }
        let x = min(max(p, 0), 1)
        return Color(red: 0.35 + 0.61 * x, green: 0.75 - 0.20 * x, blue: 0.50 - 0.30 * x)
    }
}
