import Foundation

struct DailyUsage: Sendable {
    let date: String
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int
    var totalTokens: Int
    var sessionCount: Int
    var sessions: Set<String>
    var models: Set<String>
    var projects: Set<String>
    var perAgentBreakdown: [Agent: AgentDayUsage]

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
            sessions: [],
            models: [],
            projects: [],
            perAgentBreakdown: [:]
        )
    }

    mutating func merge(_ other: AssistantMessage) {
        inputTokens += other.inputTokens
        outputTokens += other.outputTokens
        cacheCreationTokens += other.cacheCreationTokens
        cacheReadTokens += other.cacheReadTokens
        totalTokens += other.inputTokens + other.outputTokens + other.cacheCreationTokens + other.cacheReadTokens
        sessions.insert(other.sessionId)
        sessionCount = sessions.count
        models.insert(other.model)
        if !other.projectPath.isEmpty {
            projects.insert(other.projectPath)
        }
    }

    struct AgentDayUsage: Sendable {
        var inputTokens: Int
        var outputTokens: Int
        var cacheCreationTokens: Int
        var cacheReadTokens: Int
        var totalTokens: Int
        var sessionCount: Int
        var models: Set<String>
    }
}
