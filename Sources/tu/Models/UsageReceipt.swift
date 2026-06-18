import Foundation

struct UsageReceipt: Sendable {
    struct ModelLine: Sendable {
        let modelName: String
        let totalTokens: Int
    }
    struct AgentEntry: Sendable {
        let agent: Agent
        let models: [ModelLine]
        let inputTokens: Int
        let outputTokens: Int
        let cacheTokens: Int
        let totalTokens: Int
        let inputCost: Double
        let outputCost: Double
        let cacheCost: Double
        let requests: Int
        var totalCost: Double { inputCost + outputCost + cacheCost }
    }
    let generatedAt: Date
    let entries: [AgentEntry]
    let activeDays: Int
    let totalRequests: Int
    let longestStreak: Int
    let currentStreak: Int
}

extension Agent {
    var receiptLabel: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .openCode: "OpenCode"
        }
    }
}
