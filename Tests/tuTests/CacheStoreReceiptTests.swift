import Foundation
import Testing
@testable import tu

private func makeCache(_ messages: [AssistantMessage], agent: Agent = .claudeCode) -> CacheStore {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages(messages)
    cache.rebuildAggregates(agent: agent)
    return cache
}

private func msg(
    _ model: String,
    inputTokens: Int = 0,
    outputTokens: Int = 0,
    cacheCreationTokens: Int = 0,
    cacheReadTokens: Int = 0,
    sessionId: String = "s1",
    dedupKey: String
) -> AssistantMessage {
    AssistantMessage(
        agent: .claudeCode, date: "2026-06-25", hour: 10,
        sessionId: sessionId, projectPath: "/p", model: model,
        inputTokens: inputTokens, outputTokens: outputTokens,
        cacheCreationTokens: cacheCreationTokens, cacheReadTokens: cacheReadTokens,
        dedupKey: dedupKey, filePath: "/f", timestamp: 0
    )
}

@Test func testReceiptDataReturnsNilForEmptyCache() {
    let cache = makeCache([])
    #expect(cache.receiptData(dateRange: nil, models: nil) == nil)
}

@Test func testReceiptDataAggregatesByModel() {
    let cache = makeCache([
        msg("claude-3-opus", inputTokens: 100, outputTokens: 50, dedupKey: "d1"),
        msg("claude-3-opus", inputTokens: 200, outputTokens: 100, dedupKey: "d2"),
        msg("gpt-4", inputTokens: 50, outputTokens: 25, dedupKey: "d3")
    ])
    let receipt = cache.receiptData(dateRange: nil, models: nil)!
    #expect(receipt.models.count == 2)
    // Ordered by total tokens DESC; claude-3-opus totals 450 vs gpt-4's 75.
    #expect(receipt.models[0].normalizedModel == "claude-3-opus")
    #expect(receipt.models[0].totalTokens == 450)
    #expect(receipt.models[1].normalizedModel == "gpt-4")
    #expect(receipt.models[1].totalTokens == 75)
}

@Test func testReceiptDataSumsTokensAcrossModels() {
    let cache = makeCache([
        msg("claude-3-opus", inputTokens: 100, outputTokens: 50,
            cacheCreationTokens: 30, cacheReadTokens: 20, dedupKey: "d1"),
        msg("gpt-4", inputTokens: 50, outputTokens: 25, dedupKey: "d2")
    ])
    let receipt = cache.receiptData(dateRange: nil, models: nil)!
    #expect(receipt.inputTokens == 150)
    #expect(receipt.outputTokens == 75)
    #expect(receipt.cacheTokens == 50)
    #expect(receipt.totalTokens == 275)
    #expect(receipt.totalRequests == 2)
}

@Test func testReceiptDataFiltersByModel() {
    let cache = makeCache([
        msg("claude-3-opus", inputTokens: 100, dedupKey: "d1"),
        msg("gpt-4", inputTokens: 50, dedupKey: "d2")
    ])
    let receipt = cache.receiptData(dateRange: nil, models: ["claude-3-opus"])!
    #expect(receipt.models.count == 1)
    #expect(receipt.models[0].normalizedModel == "claude-3-opus")
    #expect(receipt.inputTokens == 100)
    #expect(receipt.totalRequests == 1)
}

@Test func testReceiptDataEmptyModelFilterReturnsAllRows() {
    let cache = makeCache([
        msg("claude-3-opus", inputTokens: 100, dedupKey: "d1"),
        msg("gpt-4", inputTokens: 50, dedupKey: "d2")
    ])
    // Empty set should behave like `nil` — no filtering.
    let receipt = cache.receiptData(dateRange: nil, models: [])!
    #expect(receipt.models.count == 2)
}

@Test func testReceiptDataUnknownModelFilterReturnsNil() {
    let cache = makeCache([
        msg("claude-3-opus", inputTokens: 100, dedupKey: "d1")
    ])
    // Filter excludes all rows → anyRows stays false → returns nil.
    #expect(cache.receiptData(dateRange: nil, models: ["nonexistent-model"]) == nil)
}
