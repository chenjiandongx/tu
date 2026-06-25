import Foundation
import AppKit

/// Three locally-parsed agent CLIs (Claude Code, Codex, OpenCode). `rawValue` is the SQLite storage key.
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

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        case .openCode: "opencode-logo-light"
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
