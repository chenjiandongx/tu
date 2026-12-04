import Foundation

// Quota needs finer granularity than `Agent`: Kimi and MiniMax have no
// local parsers (they surface via OpenCode under `.openCode`), so mixing
// them into `Agent` would pollute the heatmap/project/model tabs.
/// Network-bound quota agents. Superset of `Agent` adding Kimi and MiniMax, which surface only via external credential stores.
enum QuotaAgent: String, CaseIterable, Codable, Sendable {
    case agy, claudeCode, codex, glm, kimi, minimax, openCode

    var displayName: String {
        switch self {
        case .agy: "AGY"
        case .claudeCode: "ClaudeCode"
        case .codex: "ChatGPT"
        case .glm: "GLM"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        case .openCode: "OpenCode"
        }
    }

    func displayName(plan: String?) -> String {
        guard let plan, !plan.isEmpty else { return displayName }
        let tier = self == .codex && plan.lowercased() == "prolite" ? "Pro" : plan.capitalized
        return "\(displayName) (\(tier))"
    }

    var iconName: String {
        switch self {
        case .agy: "antigravity"
        case .claudeCode: "claude"
        case .codex: "openai"
        case .glm: "glm"
        case .kimi: "kimi"
        case .minimax: "minimax"
        case .openCode: "opencode-logo-light"
        }
    }

    var sfSymbol: String {
        switch self {
        case .agy: "a.square"
        case .claudeCode: "sparkles"
        case .codex: "cube"
        case .glm: "cpu"
        case .kimi: "moon"
        case .minimax: "play.rectangle"
        case .openCode: "terminal"
        }
    }
}
