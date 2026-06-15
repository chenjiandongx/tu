import Foundation

enum Metric: String, CaseIterable, Identifiable, Codable {
    case totalTokens
    case requestCount
    case cost

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .totalTokens: "Tokens"
        case .requestCount: "Requests"
        case .cost: "Cost"
        }
    }

    func value(for usage: DailyUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .requestCount: usage.requestCount
        case .cost: Int(usage.costUSD * 1_000_000) // micro-USD: avoids float rounding in SQLite INTEGER
        }
    }

    func value(for usage: DailyUsage.AgentDayUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .requestCount: usage.requestCount
        case .cost: Int(usage.costUSD * 1_000_000) // micro-USD
        }
    }
}
