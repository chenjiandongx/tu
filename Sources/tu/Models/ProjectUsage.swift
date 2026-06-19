import Foundation

struct ProjectUsage: Sendable {
    let projectPath: String
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int
    var totalTokens: Int
    var requestCount: Int
    var sessionCount: Int
    var sessions: Set<String>
    var costUSD: Double = 0

    var displayName: String {
        URL(fileURLWithPath: projectPath).lastPathComponent
    }

    var disambiguatedName: String { Self.disambiguatedName(projectPath) }

    static func disambiguatedName(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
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
            requestCount: 0,
            sessionCount: 0,
            sessions: []
        )
    }
}
