import Foundation

enum Metric: String, CaseIterable, Identifiable, Codable {
    case totalTokens
    case inputTokens
    case outputTokens
    case cacheTokens
    case sessionCount

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .totalTokens: "Total Tokens"
        case .inputTokens: "Input Tokens"
        case .outputTokens: "Output Tokens"
        case .cacheTokens: "Cache Tokens"
        case .sessionCount: "Sessions"
        }
    }

    func value(for usage: DailyUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .inputTokens: usage.inputTokens
        case .outputTokens: usage.outputTokens
        case .cacheTokens: usage.cacheCreationTokens + usage.cacheReadTokens
        case .sessionCount: usage.sessionCount
        }
    }

    func value(for usage: DailyUsage.AgentDayUsage) -> Int {
        switch self {
        case .totalTokens: usage.totalTokens
        case .inputTokens: usage.inputTokens
        case .outputTokens: usage.outputTokens
        case .cacheTokens: usage.cacheCreationTokens + usage.cacheReadTokens
        case .sessionCount: usage.sessionCount
        }
    }
}
