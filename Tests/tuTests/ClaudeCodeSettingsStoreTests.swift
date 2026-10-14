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
}
