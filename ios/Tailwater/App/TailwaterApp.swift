import SwiftUI

@main
struct TailwaterApp: App {
    @State private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DamListView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.water)
                .task { await store.refreshAll() }
                .onChange(of: phase) { _, p in
                    if p == .active, (store.lastRefresh ?? .distantPast).timeIntervalSinceNow < -300 {
                        Task { await store.refreshAll() }
                    }
                }
        }
    }
}

enum Theme {
    static let bg = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let card = Color(red: 0.12, green: 0.13, blue: 0.17)
    static let water = Color(red: 0.30, green: 0.62, blue: 0.86)
    static let gen = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let calm = Color(red: 0.35, green: 0.75, blue: 0.50)
    static let muted = Color.white.opacity(0.55)

    /// Colour for a probability of generation (green = calm water, orange = generating).
    static func risk(_ p: Double) -> Color {
        let x = min(max(p, 0), 1)
        return Color(red: 0.35 + 0.61 * x, green: 0.75 - 0.20 * x, blue: 0.50 - 0.30 * x)
    }
}
