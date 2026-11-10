import Foundation
import AppKit

/// Locally-parsed agent CLIs (Claude Code, Codex, OpenCode, Kimi Code, ZCode). `rawValue` is the SQLite storage key.
enum Agent: String, CaseIterable, Identifiable, Codable, Sendable {
    case claudeCode = "claude_code"
    case codex = "codex"
    case openCode = "opencode"
    case kimiCode = "kimi_code"
    case zcode = "zcode"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode: "ClaudeCode"
        case .codex: "Codex"
        case .openCode: "OpenCode"
        case .kimiCode: "KimiCode"
        case .zcode: "ZCode"
        }
    }

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        case .openCode: "opencode-logo-light"
        case .kimiCode: "kimi"
        case .zcode: "glm"
        }
    }

    var icon: String {
        switch self {
        case .claudeCode: "sparkles"
        case .codex: "cube"
        case .openCode: "terminal"
        case .kimiCode: "moon"
        case .zcode: "z.square"
        }
    }
}
