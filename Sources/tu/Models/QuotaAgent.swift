import Foundation

// Separate from `Agent` (claudeCode | codex | openCode) which models local log
// sources. Quota needs finer granularity: Kimi and MiniMax have no local parsers
// (they appear via OpenCode under `.openCode`). Mixing them into `Agent` would
// pollute the heatmap/project/model tabs.
enum QuotaAgent: String, CaseIterable, Codable, Sendable {
    case claudeCode, codex, glm, kimi, minimax

    var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .glm: "GLM Coding Plan"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        }
    }

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        case .glm: "opencode-logo-light"
        case .kimi: "opencode-logo-light"
        case .minimax: "opencode-logo-light"
        }
    }

    var sfSymbol: String {
        switch self {
        case .claudeCode: "sparkles"
        case .codex: "cube"
        case .glm: "cpu"
        case .kimi: "moon"
        case .minimax: "play.rectangle"
        }
    }
}
