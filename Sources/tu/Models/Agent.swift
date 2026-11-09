import Foundation
import AppKit

/// Locally-parsed agent CLIs (Claude Code, Codex, OpenCode, Kimi Code). `rawValue` is the SQLite storage key.
enum Agent: String, CaseIterable, Identifiable, Codable, Sendable {
    case claudeCode = "claude_code"
    case codex = "codex"
    case openCode = "opencode"
    case kimiCode = "kimi_code"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode: "ClaudeCode"
        case .codex: "Codex"
        case .openCode: "OpenCode"
        case .kimiCode: "KimiCode"
        }
    }

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        case .openCode: "opencode-logo-light"
        case .kimiCode: "kimi"
        }
    }

    var icon: String {
        switch self {
        case .claudeCode: "sparkles"
        case .codex: "cube"
        case .openCode: "terminal"
        case .kimiCode: "moon"
        }
    }
}
