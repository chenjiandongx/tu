import Foundation

/// One row of the contribution heatmap. `value` is the metric total; `level` is the 0–4 quartile bucket.
struct WallDay: Identifiable {
    let id: String
    let date: String
    let value: Int
    let level: Int // 0-4
    let usage: DailyUsage
}
