import Foundation

struct SessionSummary: Sendable, Identifiable {
    var id: String { "\(agent.rawValue)|\(projectPath)|\(sessionId)" }
    let sessionId: String
    let agent: Agent
    let projectPath: String
    let title: String?
    let startedAt: TimeInterval
    let endedAt: TimeInterval
    let date: String
    var requestCount: Int
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int
    var costUSD: Double
    // Ordered by first use within the session; first element is the "primary" model.
    var models: [String]

    var totalTokens: Int { inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens }
    var durationSeconds: TimeInterval { endedAt - startedAt }
    var isMultiModel: Bool { models.count > 1 }
}
