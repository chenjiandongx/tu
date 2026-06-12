import Foundation

struct AssistantMessage {
    let agent: Agent
    let date: String
    let hour: Int
    let sessionId: String
    let projectPath: String
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    let dedupKey: String
    let filePath: String
    let timestamp: Double = 0
}
