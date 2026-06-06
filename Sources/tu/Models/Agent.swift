import Foundation

enum Agent: String, CaseIterable, Identifiable, Codable, Sendable {
    case claudeCode = "claude_code"
    case codex = "codex"
    case openCode = "opencode"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode: "ClaudeCode"
        case .codex: "Codex"
        case .openCode: "OpenCode"
        }
    }

    var icon: String {
        switch self {
        case .claudeCode: "sparkles"
        case .codex: "cube"
        case .openCode: "terminal"
        }
    }
}
