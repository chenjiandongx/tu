import Foundation
import Testing
@testable import tu

// Pins the SQL→PricingEngine wiring inside computeCosts (CacheStore+Aggregates).
// All existing CacheStore tests only assert costUSD > 0, so an off-by-one in
// column binding (sqlite3_column_int64(stmt, N)) or a broken normalized_model
// join would slip through.

private let sonnet4Input = 3e-6
private let costFixturePricing: [String: ModelPricing] = [
    "claude-sonnet-4": ModelPricing(
        input: sonnet4Input, output: 1.5e-5, cacheCreation: 3.75e-6, cacheRead: 3e-7
    )
]

private func makeMessage(
    date: String, hour: Int, sessionId: String, dedupKey: String,
    inputTokens: Int, outputTokens: Int = 0,
    model: String = "claude-sonnet-4"
) -> AssistantMessage {
    AssistantMessage(
        agent: .claudeCode, date: date, hour: hour,
        sessionId: sessionId, projectPath: "/a", model: model,
        inputTokens: inputTokens, outputTokens: outputTokens,
        cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: dedupKey, filePath: "/f1", timestamp: 0
    )
}

@Test func testComputeCostsMatchesExpectedForKnownModel() async {
    await withPricing(costFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")
        cache.insertMessages([makeMessage(
            date: "2026-06-05", hour: 10, sessionId: "s1", dedupKey: "c1",
            inputTokens: 1000, outputTokens: 100
        )])
        cache.rebuildAggregates(agent: .claudeCode)

        // expected = 1000 * 3e-6 + 100 * 1.5e-5 = 0.003 + 0.0015 = 0.0045 USD
        let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
        #expect(abs(cost - 0.0045) < 1e-9)
    }
}

@Test func testComputeCostsZeroForUnknownModel() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([makeMessage(
        date: "2026-06-05", hour: 10, sessionId: "s1", dedupKey: "u1",
        inputTokens: 1000, outputTokens: 100,
        model: "unknown"
    )])
    cache.rebuildAggregates(agent: .claudeCode)

    let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
    #expect(cost == 0)
}

@Test func testComputeCostsAggregatesAcrossRows() async {
    await withPricing(costFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")
        cache.insertMessages([
            makeMessage(date: "2026-06-05", hour: 9, sessionId: "s1", dedupKey: "a1",
                        inputTokens: 1000),
            makeMessage(date: "2026-06-05", hour: 10, sessionId: "s2", dedupKey: "a2",
                        inputTokens: 1000)
        ])
        cache.rebuildAggregates(agent: .claudeCode)

        // expected = 2000 * 3e-6 = 0.006 USD
        let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
        #expect(abs(cost - 0.006) < 1e-9)
    }
}

@Test func testComputeCostsUsesNormalizedModel() async {
    await withPricing(costFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")
        // All three variants normalize to claude-sonnet-4 (strip date suffix + -latest).
        cache.insertMessages([
            makeMessage(date: "2026-06-05", hour: 9, sessionId: "s1", dedupKey: "n1",
                        inputTokens: 1000),
            makeMessage(date: "2026-06-05", hour: 10, sessionId: "s2", dedupKey: "n2",
                        inputTokens: 1000,
                        model: "claude-sonnet-4-20250514"),
            makeMessage(date: "2026-06-05", hour: 11, sessionId: "s3", dedupKey: "n3",
                        inputTokens: 1000,
                        model: "claude-sonnet-4-latest")
        ])
        cache.rebuildAggregates(agent: .claudeCode)

        // Each row contributes 1000 * sonnet4Input = 0.003; three rows → 0.009.
        // If normalization failed on any row, that row would price at 0.
        let cost = cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD ?? -1
        #expect(abs(cost - (3000 * sonnet4Input)) < 1e-9)
    }
}

@Test func testModelUsageFlagsUnpricedModels() async {
    await withPricing(costFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")
        cache.insertMessages([
            makeMessage(date: "2026-06-05", hour: 10, sessionId: "s1", dedupKey: "p1",
                        inputTokens: 1000, model: "claude-sonnet-4"),
            makeMessage(date: "2026-06-05", hour: 11, sessionId: "s1", dedupKey: "p2",
                        inputTokens: 1000, model: "totally-fake-model-xyz")
        ])
        cache.rebuildAggregates(agent: .claudeCode)

        let models = cache.modelUsage(agent: nil, dateRange: nil)
        #expect(models.first(where: { $0.model == "claude-sonnet-4" })?.isPriced == true)
        #expect(models.first(where: { $0.model == "totally-fake-model-xyz" })?.isPriced == false)
    }
}
