import Foundation

// Quota needs finer granularity than `Agent`: Kimi and MiniMax have no
// local parsers (they surface via OpenCode under `.openCode`), so mixing
// them into `Agent` would pollute the heatmap/project/model tabs.
/// Network-bound quota agents. Superset of `Agent` adding Kimi and MiniMax, which have no local parsers and surface only via the OpenCode auth store.
enum QuotaAgent: String, CaseIterable, Codable, Sendable {
    case claudeCode, codex, glm, kimi, minimax

    var displayName: String {
        switch self {
        case .claudeCode: "ClaudeCode"
        case .codex: "ChatGPT"
        case .glm: "GLM"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        }
    }

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        case .glm: "glm"
        case .kimi: "kimi"
        case .minimax: "minimax"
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
