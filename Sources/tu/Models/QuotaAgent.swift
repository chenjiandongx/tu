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
        case .glm: "GLM"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        }
    }

    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "openai"
        // TODO: replace with official GLM (Zhipu) SVG — official brand page only
        // ships PNG/WebP, and simple-icons does not carry this mark yet.
        case .glm: "opencode-logo-light"
        // TODO: replace with official Kimi (Moonshot) SVG — same situation as GLM.
        case .kimi: "opencode-logo-light"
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
