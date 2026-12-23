import SwiftUI
#if os(iOS)
import BackgroundTasks
#endif

@main
struct TailwaterApp: App {
    @State private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    #if os(iOS)
    init() { RiverSync.shared.activate() }
    #endif

    var body: some Scene {
        WindowGroup {
            DamListView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.water)
                .task {
                    // Load now, then every 10 minutes while the app is running. iOS pauses this loop in the
                    // background; on the Mac it keeps the open window current.
                    await store.refreshAll()
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(600))
                        await store.refreshIfStale(540)
                    }
                }
                .onChange(of: phase) { _, p in
                    if p == .active { Task { await store.refreshIfStale(300) } }
                    #if os(iOS)
                    if p == .background { Self.scheduleAppRefresh() }
                    #endif
                }
        }
        #if os(iOS)
        // Background refresh about every 30 minutes (iOS picks the actual time), so the app opens to recent data.
        .backgroundTask(.appRefresh(Self.refreshTaskId)) {
            Self.scheduleAppRefresh()
            await store.refreshAll()
        }
        #endif
    }

    #if os(iOS)
    static let refreshTaskId = "com.crcaldwell.Tailwater.refresh"

    static func scheduleAppRefresh() {
        let r = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
    #endif
}

enum Theme {
    static let bg = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let card = Color(red: 0.12, green: 0.13, blue: 0.17)
    static let water = Color(red: 0.30, green: 0.62, blue: 0.86)
    static let gen = Color(red: 0.96, green: 0.55, blue: 0.20)
    static let calm = Color(red: 0.35, green: 0.75, blue: 0.50)
    static let muted = Color.white.opacity(0.55)

    /// Colour for a probability of generation (green = calm water, orange = generating, grey = unknown).
    static func risk(_ p: Double?) -> Color {
        guard let p else { return RiverPalette.unknown.opacity(0.4) }
        let x = min(max(p, 0), 1)
        return Color(red: 0.35 + 0.61 * x, green: 0.75 - 0.20 * x, blue: 0.50 - 0.30 * x)
    }
}
