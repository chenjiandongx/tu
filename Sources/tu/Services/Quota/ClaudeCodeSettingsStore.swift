import Foundation

// Reads the `env` block of Claude Code's ~/.claude/settings.json. Users who
// run Claude Code on the Kimi plan point ANTHROPIC_BASE_URL at Kimi's
// Anthropic-compatible endpoint and authenticate with ANTHROPIC_AUTH_TOKEN,
// which doubles as the Kimi for Coding API key.
final class ClaudeCodeSettingsStore: Sendable {
    private let env: [String: String]

    init(path: URL? = nil) {
        let resolved = path ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/settings.json")
        self.env = ClaudeCodeSettingsStore.loadEnv(at: resolved)
    }

    // Hosts that accept a Kimi for Coding key as ANTHROPIC_AUTH_TOKEN.
    // Exact match only — a suffix match would send the token to lookalikes.
    private static let kimiHosts: Set<String> = ["api.kimi.com", "api.moonshot.cn", "api.moonshot.ai"]

    // Explicit Kimi keys win; the Anthropic token counts only when the base
    // URL actually points at Kimi — never hand an Anthropic credential to a
    // third-party endpoint.
    func kimiAPIKey() -> String? {
        if let key = env["KIMI_API_KEY"] ?? env["MOONSHOT_API_KEY"], !key.isEmpty {
            return key
        }
        guard let base = env["ANTHROPIC_BASE_URL"],
              let host = URL(string: base)?.host,
              Self.kimiHosts.contains(host),
              let token = env["ANTHROPIC_AUTH_TOKEN"], !token.isEmpty
        else { return nil }
        return token
    }

    // Same contract as kimiAPIKey, gated on the OpenCode Go gateway: the
    // Anthropic key counts only when the base URL actually points at the Go
    // subscription endpoint — never hand an Anthropic credential to a
    // third-party endpoint. cc-switch's preset uses ANTHROPIC_API_KEY; Claude
    // Code setups use ANTHROPIC_AUTH_TOKEN.
    func openCodeAPIKey() -> String? {
        if let key = env["OPENCODE_API_KEY"], !key.isEmpty {
            return key
        }
        guard let base = env["ANTHROPIC_BASE_URL"],
              OpenCodeGoGateway.matches(base),
              let token = env["ANTHROPIC_API_KEY"] ?? env["ANTHROPIC_AUTH_TOKEN"], !token.isEmpty
        else { return nil }
        return token
    }

    private static func loadEnv(at url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let env = root["env"] as? [String: Any]
        else { return [:] }
        return env.compactMapValues { $0 as? String }
    }
}
