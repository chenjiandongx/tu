import Foundation
import Testing
@testable import tu

@Suite struct QuotaCacheTests {
    @Test func roundTripPreservesAllAgents() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-cache-\(UUID().uuidString).json")
        let cache = QuotaCache(url: url)

        let snapshot: [QuotaAgent: SubscriptionQuota] = [
            .claudeCode: SubscriptionQuota(
                credentialStatus: .valid, credentialMessage: nil, success: true,
                tiers: [QuotaTier(name: QuotaTier.fiveHour, utilization: 42.5, resetsAt: Date(timeIntervalSince1970: 1_800_000_000))],
                extraUsage: nil, error: nil, queriedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            .minimax: SubscriptionQuota(
                credentialStatus: .expired, credentialMessage: "expired", success: false,
                tiers: [], extraUsage: nil, error: nil, queriedAt: nil
            )
        ]
        await cache.save(snapshot)

        let loaded = cache.load()
        #expect(loaded.count == 2)
        #expect(loaded[.claudeCode]?.success == true)
        #expect(loaded[.claudeCode]?.tiers.first?.utilization == 42.5)
        #expect(loaded[.minimax]?.credentialStatus == .expired)
        try? FileManager.default.removeItem(at: url)
    }

    @Test func corruptJSONReturnsEmpty() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-corrupt-\(UUID().uuidString).json")
        try? Data("{not valid json".utf8).write(to: url)
        let cache = QuotaCache(url: url)
        #expect(cache.load().isEmpty)
        try? FileManager.default.removeItem(at: url)
    }

    @Test func missingFileReturnsEmpty() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-missing-\(UUID().uuidString).json")
        let cache = QuotaCache(url: url)
        #expect(cache.load().isEmpty)
    }
}

@Suite struct OpenCodeAuthStoreTests {
    @Test func readsAPIKeyEntries() throws {
        let json = """
        {
          "kimi-for-coding": {"type": "api", "key": "kimi-abc"},
          "zai-coding-plan": {"type": "api", "key": "zai-xyz"},
          "github-copilot": {"type": "oauth", "access": "abc", "refresh": "def"}
        }
        """
        let url = try tempFile(containing: json, prefix: "opencode-auth")
        let store = OpenCodeAuthStore(path: url)
        #expect(store.key(for: "kimi-for-coding") == "kimi-abc")
        #expect(store.key(for: "zai-coding-plan") == "zai-xyz")
        // OAuth entries must be filtered out — no `key` field.
        #expect(store.key(for: "github-copilot") == nil)
        #expect(store.key(for: "unknown") == nil)
    }

    @Test func mixedValueTypesDontBreakParsing() throws {
        // OAuth entries include non-string fields (e.g. github-copilot has
        // `expires: <int>`). A whole-dict cast to [String: [String: String]]
        // would silently wipe all entries — parse each entry independently.
        let json = """
        {
          "github-copilot": {"type": "oauth", "access": "abc", "refresh": "def", "expires": 1893456000},
          "zai-coding-plan": {"type": "api", "key": "zai-xyz"}
        }
        """
        let url = try tempFile(containing: json, prefix: "opencode-auth")
        let store = OpenCodeAuthStore(path: url)
        #expect(store.key(for: "zai-coding-plan") == "zai-xyz")
    }

    @Test func missingFileIsEmpty() {
        let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/path/auth.json"))
        #expect(store.key(for: "kimi-for-coding") == nil)
    }

    @Test func malformedJSONIsEmpty() throws {
        let url = try tempFile(containing: "{broken", prefix: "opencode-bad")
        let store = OpenCodeAuthStore(path: url)
        #expect(store.key(for: "kimi-for-coding") == nil)
    }
}
