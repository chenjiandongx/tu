import Foundation
import Testing
@testable import tu

@Suite struct ClaudeCodeSettingsStoreTests {
    @Test func explicitKimiKeyWinsOverToken() throws {
        let url = try tempFile(containing: """
        {"env":{"KIMI_API_KEY":"explicit-key","ANTHROPIC_BASE_URL":"https://api.kimi.com","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).kimiAPIKey() == "explicit-key")
    }

    @Test func kimiHostGatesAnthropicToken() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://api.kimi.com/anthropic","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).kimiAPIKey() == "token-key")
    }

    @Test func anthropicHostRejectsToken() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://api.anthropic.com","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).kimiAPIKey() == nil)
    }

    @Test func lookalikeHostRejectsToken() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://api.kimi.com.evil.example","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).kimiAPIKey() == nil)
    }

    @Test func missingFileReturnsNil() {
        let store = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
        #expect(store.kimiAPIKey() == nil)
    }

    // MARK: - OpenCode

    @Test func explicitOpenCodeKeyWins() throws {
        let url = try tempFile(containing: """
        {"env":{"OPENCODE_API_KEY":"explicit-key","ANTHROPIC_BASE_URL":"https://api.anthropic.com","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).openCodeAPIKey() == "explicit-key")
    }

    @Test func goGatewayGatesAnthropicKey() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://opencode.ai/zen/go","ANTHROPIC_API_KEY":"cc-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).openCodeAPIKey() == "cc-key")
    }

    @Test func authTokenFallsBack() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://opencode.ai/inference/go","ANTHROPIC_AUTH_TOKEN":"token-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).openCodeAPIKey() == "token-key")
    }

    // Plain /zen is the pay-as-you-go product, not the Go subscription.
    @Test func zenPayAsYouGoBaseRejectsKey() throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://opencode.ai/zen","ANTHROPIC_API_KEY":"payg-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).openCodeAPIKey() == nil)
    }

    @Test(arguments: ["api.anthropic.com", "opencode.ai.evil.example"])
    func unrelatedHostRejectsOpenCodeToken(host: String) throws {
        let url = try tempFile(containing: """
        {"env":{"ANTHROPIC_BASE_URL":"https://\(host)/zen/go","ANTHROPIC_API_KEY":"anthropic-key"}}
        """, prefix: "claude-settings")
        #expect(ClaudeCodeSettingsStore(path: url).openCodeAPIKey() == nil)
    }
}
