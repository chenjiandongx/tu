import Foundation
import Testing
@testable import tu

// Pins the SQL→PricingEngine wiring inside computeCosts (CacheStore+Aggregates).
// All existing CacheStore tests only assert costUSD > 0, so an off-by-one in
// column binding (sqlite3_column_int64(stmt, N)) or a broken normalized_model
// join would slip through. These tests drive the real :memory: CacheStore and
// real PricingEngine singleton (loaded from Resources/Pricing.json via the tu
// module's Bundle.module, which is reachable from tests — see
// PricingEngineTests.testKnownModelPricing for prior art).

// claude-sonnet-4 rates in Pricing.json (USD per token):
//   input=3e-6, output=1.5e-5, cacheCreation=3.75e-6, cacheRead=3e-7
private let sonnet4Input = 3e-6

private func makeMessage(
    date: String, hour: Int, sessionId: String, dedupKey: String,
    model: String,
    inputTokens: Int, outputTokens: Int,
    cacheCreationTokens: Int = 0, cacheReadTokens: Int = 0
) -> AssistantMessage {
    AssistantMessage(
        agent: .claudeCode, date: date, hour: hour,
        sessionId: sessionId, projectPath: "/a", model: model,
        inputTokens: inputTokens, outputTokens: outputTokens,
        cacheCreationTokens: cacheCreationTokens, cacheReadTokens: cacheReadTokens,
        dedupKey: dedupKey, filePath: "/f1", timestamp: 0
    )
}

@Test func testComputeCostsMatchesExpectedForKnownModel() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([makeMessage(
        date: "2026-06-05", hour: 10, sessionId: "s1", dedupKey: "c1",
        model: "claude-sonnet-4",
        inputTokens: 1000, outputTokens: 100
    )])
    cache.rebuildAggregates(agent: .claudeCode)

    // expected = 1000 * 3e-6 + 100 * 1.5e-5 = 0.003 + 0.0015 = 0.0045 USD
    let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
    #expect(abs(cost - 0.0045) < 1e-9)
}

@Test func testComputeCostsZeroForUnknownModel() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([makeMessage(
        date: "2026-06-05", hour: 10, sessionId: "s1", dedupKey: "u1",
        model: "unknown",
        inputTokens: 1000, outputTokens: 100
    )])
    cache.rebuildAggregates(agent: .claudeCode)

    let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
    #expect(cost == 0)
}

@Test func testComputeCostsAggregatesAcrossRows() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(date: "2026-06-05", hour: 9, sessionId: "s1", dedupKey: "a1",
                    model: "claude-sonnet-4", inputTokens: 1000, outputTokens: 0),
        makeMessage(date: "2026-06-05", hour: 10, sessionId: "s2", dedupKey: "a2",
                    model: "claude-sonnet-4", inputTokens: 1000, outputTokens: 0)
    ])
    cache.rebuildAggregates(agent: .claudeCode)

    // expected = 2000 * 3e-6 = 0.006 USD
    let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
    #expect(abs(cost - 0.006) < 1e-9)
}

@Test func testComputeCostsUsesNormalizedModel() {
    let cache = CacheStore(dbPath: ":memory:")
    // All three variants normalize to claude-sonnet-4 (strip date suffix + -latest).
    cache.insertMessages([
        makeMessage(date: "2026-06-05", hour: 9, sessionId: "s1", dedupKey: "n1",
                    model: "claude-sonnet-4", inputTokens: 1000, outputTokens: 0),
        makeMessage(date: "2026-06-05", hour: 10, sessionId: "s2", dedupKey: "n2",
                    model: "claude-sonnet-4-20250514", inputTokens: 1000, outputTokens: 0),
        makeMessage(date: "2026-06-05", hour: 11, sessionId: "s3", dedupKey: "n3",
                    model: "claude-sonnet-4-latest", inputTokens: 1000, outputTokens: 0)
    ])
    cache.rebuildAggregates(agent: .claudeCode)

    // Each row contributes 1000 * sonnet4Input = 0.003; three rows → 0.009.
    // If normalization failed on any row, that row would price at 0.
    let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
    #expect(abs(cost - (3000 * sonnet4Input)) < 1e-9)
}
