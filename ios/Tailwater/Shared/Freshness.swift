import SwiftUI

/// "Feed updated 12 min ago" from the feed's generated_at, ticking every minute. Past 90 minutes it turns amber.
/// It says when our server last published, never when the river was measured (that is DamFeed.observedText).
struct FreshnessLabel: View {
    let generatedAt: Date?
    var compact = false
    /// When the app last checked the server. The feed itself is rebuilt about every 30 minutes, so a refresh
    /// often finds nothing newer; saying "checked just now" shows the tap worked.
    var checkedAt: Date? = nil

    static let amber = Color(red: 0.98, green: 0.74, blue: 0.30)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            if let g = generatedAt {
                let mins = max(0, Int(ctx.date.timeIntervalSince(g) / 60))
                if mins > 90 {
                    Label(compact ? "Feed delayed · \(Self.ago(mins))" : "Feed may be delayed · updated \(Self.ago(mins))",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Self.amber)
                } else if let c = checkedAt, ctx.date.timeIntervalSince(c) < 120, mins >= 1 {
                    Text("Feed updated \(Self.ago(mins)) · checked just now")
                } else {
                    Text("Feed updated \(Self.ago(mins))")
                }
            }
        }
    }

    static func ago(_ mins: Int) -> String {
        if mins < 1 { return "just now" }
        if mins < 60 { return "\(mins) min ago" }
        let h = mins / 60, m = mins % 60
        if h >= 24 { return "\(h / 24) d ago" }
        return m == 0 ? "\(h) h ago" : "\(h) h \(m) min ago"
    }
}
