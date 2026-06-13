import Foundation

enum Metric: String, CaseIterable, Identifiable, Codable {
    case totalTokens
    case requestCount
    case cost

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .totalTokens: "Total Tokens"
        case .requestCount: "Requests"
        case .cost: "Cost"
        }
    }

    func value(for usage: DailyUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .requestCount: usage.requestCount
        case .cost: Int(usage.costUSD * 1_000_000)
        }
    }

    func value(for usage: DailyUsage.AgentDayUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .requestCount: usage.requestCount
        case .cost: Int(usage.costUSD * 1_000_000)
        }
    }
}
