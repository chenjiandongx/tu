import Foundation
import Testing
@testable import tu

@Test func testModelUsageFriendlyNameEmptyAndUnknown() {
    #expect(ModelUsage.friendlyName("") == "Unknown")
    #expect(ModelUsage.friendlyName("unknown") == "Unknown")
}

@Test func testModelUsageStripsDateSuffix() {
    // Date suffix `-YYYYMMDD` is stripped before resolution so day-variants aggregate.
    #expect(ModelUsage.friendlyName("claude-3-opus") == ModelUsage.friendlyName("claude-3-opus-20240101"))
}

@Test func testModelUsageResolvesClaudeTierOrder() {
    // Rule rewrites `claude-<ver>-<tier>` to `<Tier>-<ver>` so variants cluster.
    #expect(ModelUsage.friendlyName("claude-3-opus") == "Opus-3")
    #expect(ModelUsage.friendlyName("claude-sonnet-4") == "Sonnet-4")
}

@Test func testModelUsageResolvesProviderPrefixes() {
    #expect(ModelUsage.friendlyName("gpt-4") == "GPT-4")
    #expect(ModelUsage.friendlyName("glm-4.6") == "GLM-4.6")
    #expect(ModelUsage.friendlyName("kimi-k2") == "Kimi-K2")
}

@Test func testModelUsageStripsProviderRoute() {
    // Rule `^[a-zA-Z0-9_-]+/(.+)$` strips router prefixes like "anthropic/claude-...".
    #expect(ModelUsage.friendlyName("anthropic/claude-3-opus") == "Opus-3")
}

@Test func testModelUsageInstanceDefaults() {
    let usage = ModelUsage(model: "claude-3-opus", totalTokens: 1000)
    #expect(usage.inputTokens == 0)
    #expect(usage.outputTokens == 0)
    #expect(usage.cacheCreationTokens == 0)
    #expect(usage.cacheReadTokens == 0)
    #expect(usage.costUSD == 0)
    #expect(usage.friendlyName == "Opus-3")
}

@Test func testModelUsageCacheHitRateClaudeShape() {
    // Cache creation counts as a miss: 700 reads over 1000 prompt tokens.
    let usage = ModelUsage(
        model: "claude-sonnet-4", totalTokens: 2000,
        inputTokens: 100, outputTokens: 1000,
        cacheCreationTokens: 200, cacheReadTokens: 700
    )
    #expect(usage.cacheHitRate == 0.7)
}

@Test func testModelUsageCacheHitRateCodexShape() {
    // Codex has no cache creation; cached is split out of input at parse time.
    let usage = ModelUsage(
        model: "gpt-5.2", totalTokens: 2000,
        inputTokens: 300, outputTokens: 1000,
        cacheCreationTokens: 0, cacheReadTokens: 700
    )
    #expect(usage.cacheHitRate == 0.7)
}

@Test func testModelUsageCacheHitRateEdgeCases() {
    let allCached = ModelUsage(
        model: "m", totalTokens: 100, inputTokens: 0, cacheReadTokens: 100
    )
    #expect(allCached.cacheHitRate == 1.0)

    let noCaching = ModelUsage(
        model: "m", totalTokens: 100, inputTokens: 100, cacheReadTokens: 0
    )
    #expect(noCaching.cacheHitRate == 0)

    // Output-only usage has no prompt tokens — the rate is undefined, not zero.
    let outputOnly = ModelUsage(
        model: "m", totalTokens: 50, inputTokens: 0, outputTokens: 50
    )
    #expect(outputOnly.cacheHitRate == nil)
}
