import Foundation

struct WallDay: Identifiable {
    let id: String
    let date: String
    let value: Int
    let level: Int // 0-4
    let usage: DailyUsage
}
