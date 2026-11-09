import Foundation

struct DailyUsage: Sendable {
    let date: String
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int
    var totalTokens: Int
    var sessionCount: Int
    var requestCount: Int
    var activeHours: Int
    var sessions: Set<String>
    var models: Set<String>
    var projects: Set<String>
    var perAgentBreakdown: [Agent: AgentDayUsage]
    var costUSD: Double = 0

    var cacheHitRate: Double? {
        CacheHitRate.compute(
            input: inputTokens, cacheRead: cacheReadTokens, cacheCreation: cacheCreationTokens
        )
    }

    var isEmpty: Bool {
        totalTokens == 0 && sessionCount == 0
    }

    static func empty(date: String) -> DailyUsage {
        DailyUsage(
            date: date,
            inputTokens: 0,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 0,
            totalTokens: 0,
            sessionCount: 0,
            requestCount: 0,
            activeHours: 0,
            sessions: [],
            models: [],
            projects: [],
            perAgentBreakdown: [:]
        )
    }

    struct AgentDayUsage: Sendable {
        var inputTokens: Int
        var outputTokens: Int
        var cacheCreationTokens: Int
        var cacheReadTokens: Int
        var totalTokens: Int
        var sessionCount: Int
        var requestCount: Int
        var activeHours: Int
        var models: Set<String>
        var costUSD: Double = 0

        var cacheHitRate: Double? {
            CacheHitRate.compute(
                input: inputTokens, cacheRead: cacheReadTokens, cacheCreation: cacheCreationTokens
            )
        }
    }
}
