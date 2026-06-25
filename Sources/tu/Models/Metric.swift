import Foundation

/// Aggregation toggle (tokens / requests / cost) that drives every slicing view in the popover.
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
        // micro-USD so WallDataBuilder.classifyMetricValues can bucket on Int without float artifacts.
        case .cost: Int(usage.costUSD * 1_000_000)
        }
    }
}
