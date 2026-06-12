import Foundation

struct UsageSummary {
    let activeDays: Int
    let totalTokens: Int
    let totalSessions: Int
    let totalRequests: Int
    let totalActiveHours: Int
    let totalCostUSD: Double
    let longestStreak: Int
    let currentStreak: Int

    static let empty = UsageSummary(activeDays: 0, totalTokens: 0, totalSessions: 0, totalRequests: 0, totalActiveHours: 0, totalCostUSD: 0, longestStreak: 0, currentStreak: 0)
}

struct WallData {
    let days: [WallDay]
    let metric: Metric
    let summary: UsageSummary
    let projects: [String]
    let models: [String]
}
