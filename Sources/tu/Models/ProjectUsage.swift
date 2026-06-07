import Foundation

struct ProjectUsage: Sendable {
    let projectPath: String
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int
    var totalTokens: Int
    var sessionCount: Int
    var sessions: Set<String>

    var displayName: String {
        URL(fileURLWithPath: projectPath).lastPathComponent
    }

    var disambiguatedName: String {
        let url = URL(fileURLWithPath: projectPath)
        let parent = url.deletingLastPathComponent().lastPathComponent
        return "\(parent)/\(url.lastPathComponent)"
    }

    static func empty(path: String) -> ProjectUsage {
        ProjectUsage(
            projectPath: path,
            inputTokens: 0,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 0,
            totalTokens: 0,
            sessionCount: 0,
            sessions: []
        )
    }

    mutating func merge(_ msg: AssistantMessage) {
        inputTokens += msg.inputTokens
        outputTokens += msg.outputTokens
        cacheCreationTokens += msg.cacheCreationTokens
        cacheReadTokens += msg.cacheReadTokens
        totalTokens += msg.inputTokens + msg.outputTokens + msg.cacheCreationTokens + msg.cacheReadTokens
        sessions.insert(msg.sessionId)
        sessionCount = sessions.count
    }
}
