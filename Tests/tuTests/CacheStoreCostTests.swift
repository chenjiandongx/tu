import Testing
@testable import tu

private let cacheRates = ModelPricing(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)

private func costMessage(id: String, model: String = "alias", date: String = "2026-06-05") -> AssistantMessage {
    AssistantMessage(
        agent: .claudeCode, date: date, hour: 10, sessionId: "session", projectPath: "/project", model: model,
        inputTokens: 3, outputTokens: 5, cacheCreationTokens: 7, cacheReadTokens: 11,
        dedupKey: id, filePath: "/fixture", timestamp: 0
    )
}

@Test func testCachedCostReadersAgreeAcrossBucketsAliasesAndNormalizedModels() throws {
    let engine = PricingEngine(table: ["model": cacheRates], aliases: ["alias": "model"])
    let cache = CacheStore(dbPath: ":memory:", pricing: engine)
    cache.insertMessages([
        costMessage(id: "alias"), costMessage(id: "normalized", model: "vendor/MODEL-20260101")
    ])
    cache.rebuildAggregates(agent: .claudeCode)

    // Each row costs 3*1 + 5*2 + 7*3 + 11*4 = 78; distinct buckets detect swapped SQL columns.
    let expected = 156.0
    #expect(cache.perAgentDayCost(agent: .claudeCode)["2026-06-05"]?[.claudeCode] == expected)
    #expect(cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD == expected)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).reduce(0) { $0 + $1.costUSD } == expected)
    let session = try #require(cache.sessionUsage(agent: .claudeCode, dateRange: nil, projectPath: "/project").first)
    #expect(session.costUSD == expected)
    #expect(session.requestCount == 2)
    #expect(cache.projectUsage(agent: .claudeCode, dateRange: nil).first?.costUSD == expected)
}

@Test func testCachedCostsRepriceWithoutReparseAndKeepMissingPriceMarkers() throws {
    let engine = PricingEngine(table: [:], aliases: ["alias": "model"])
    let cache = CacheStore(dbPath: ":memory:", pricing: engine)
    cache.insertMessages([costMessage(id: "priced"), costMessage(id: "unknown", model: "unknown")])
    cache.rebuildAggregates(agent: .claudeCode)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).allSatisfy { !$0.isPriced && $0.costUSD == 0 })

    engine.reload(["model": cacheRates])
    let models = cache.modelUsage(agent: .claudeCode, dateRange: nil)
    let priced = try #require(models.first { $0.model == "alias" })
    let unknown = try #require(models.first { $0.model == "unknown" })
    #expect(priced.isPriced && priced.costUSD == 78)
    #expect(!unknown.isPriced && unknown.costUSD == 0)
    #expect(priced.totalTokens == 26 && priced.requestCount == 1)
    #expect(cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD == 78)
    #expect(cache.sessionUsage(agent: .claudeCode, dateRange: nil, projectPath: "/project").first?.costUSD == 78)

    engine.reload(["model": ModelPricing(input: 2, output: 4, cacheCreation: 6, cacheRead: 8)])
    #expect(cache.perAgentDayCost(agent: .claudeCode)["2026-06-05"]?[.claudeCode] == 156)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).reduce(0) { $0 + $1.requestCount } == 2)
}

@Test func testInjectedCachePricingDoesNotLeakAcrossInstancesAndDateFilters() {
    let first = CacheStore(dbPath: ":memory:", pricing: PricingEngine(table: ["alias": cacheRates]))
    let second = CacheStore(dbPath: ":memory:", pricing: PricingEngine(table: [:]))
    for cache in [first, second] {
        cache.insertMessages([costMessage(id: "today"), costMessage(id: "yesterday", date: "2026-06-04")])
        cache.rebuildAggregates(agent: .claudeCode)
    }
    #expect(first.modelUsage(agent: .claudeCode, dateRange: ("2026-06-05", "2026-06-05")).first?.costUSD == 78)
    #expect(second.modelUsage(agent: .claudeCode, dateRange: nil).first?.costUSD == 0)
}

@Test func testCachedRawIdentitiesPriceBeforeNormalizedGroupsMerge() throws {
    let engine = PricingEngine(table: [
        "one/model-20260101": cacheRates,
        "two/model-20260102": ModelPricing(input: 2, output: 4, cacheCreation: 6, cacheRead: 8)
    ])
    let cache = CacheStore(dbPath: ":memory:", pricing: engine)
    cache.insertMessages([
        costMessage(id: "first", model: "one/model-20260101"),
        costMessage(id: "second", model: "two/model-20260102")
    ])
    cache.rebuildAggregates(agent: .claudeCode)
    let models = cache.modelUsage(agent: .claudeCode, dateRange: nil)
    #expect(models.count == 1 && models.first?.model == "model")
    #expect(models.first?.isPriced == true && models.first?.costUSD == 234)
    #expect(cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD == 234)
    #expect(cache.projectUsage(agent: .claudeCode, dateRange: nil).first?.costUSD == 234)
    #expect(cache.sessionUsage(agent: .claudeCode, dateRange: nil, projectPath: "/project").first?.costUSD == 234)
    #expect(cache.modelUsageByAgent(date: "2026-06-05", agent: nil)[.claudeCode]?.first?.costUSD == 234)
    #expect(cache.modelDailyUsage(agent: .claudeCode, dateRange: nil)["2026-06-05"]?.first?.costUSD == 234)
    #expect(cache.hourlyUsage(date: "2026-06-05", agent: .claudeCode).first?.costUSD == 234)
    #expect(engine.pricing(for: "model") == nil)
}

@Test func testFutureFamilyPricesReachCachedRowsWithoutReparse() {
    let rule = PricingVariant(prefix: "family-", suffixes: ["low", "high"])
    let engine = PricingEngine(table: [:], variants: [rule])
    let cache = CacheStore(dbPath: ":memory:", pricing: engine)
    cache.insertMessages([costMessage(id: "future", model: "family-next-high")])
    cache.rebuildAggregates(agent: .claudeCode)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).first?.isPriced == false)
    engine.reload(["family-next": cacheRates])
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).first?.costUSD == 78)
    #expect(cache.dailyUsageWithBreakdown()["2026-06-05"]?.costUSD == 78)
    #expect(cache.sessionUsage(agent: .claudeCode, dateRange: nil, projectPath: "/project").first?.costUSD == 78)
}
