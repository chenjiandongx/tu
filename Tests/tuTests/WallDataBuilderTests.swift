import Testing
@testable import tu

@Test func testClassifyEmptyValues() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 0, 0])
    #expect(result == [0, 0, 0])
}

@Test func testClassifySingleValue() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 100, 0])
    #expect(result == [0, 4, 0])
}

@Test func testClassifyMultipleValues() {
    let builder = WallDataBuilder()
    // 8 non-zero values: [10, 20, 30, 40, 50, 60, 70, 80]
    // q1=25%, q2=50%, q3=75%
    let values = [0, 10, 20, 30, 40, 50, 60, 70, 80]
    let result = builder.classifyMetricValues(values)
    #expect(result[0] == 0) // zero stays level 0
    #expect(result[1] == 1) // 10 <= q1
    #expect(result[8] == 4) // 80 > q3
}

@Test func testAggregateViaCacheStore() {
    let cache = CacheStore()
    cache.fullRebuild()

    let messages = [
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1", inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: "d1", filePath: "/f1"),
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s2", projectPath: "/b", model: "m2", inputTokens: 200, outputTokens: 20, cacheCreationTokens: 5, cacheReadTokens: 0, dedupKey: "d2", filePath: "/f1"),
        AssistantMessage(agent: .claudeCode, date: "2026-06-06", hour: 9, sessionId: "s1", projectPath: "/a", model: "m1", inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 10, dedupKey: "d3", filePath: "/f1")
    ]
    cache.insertMessages(messages)
    cache.rebuildAggregates(agent: .claudeCode)

    let result = cache.getDailyUsage(agent: .claudeCode)
    #expect(result["2026-06-05"]?.inputTokens == 300)
    #expect(result["2026-06-05"]?.outputTokens == 30)
    #expect(result["2026-06-05"]?.cacheCreationTokens == 5)
    #expect(result["2026-06-05"]?.sessionCount == 2)
    #expect(result["2026-06-05"]?.models == ["m1", "m2"])

    #expect(result["2026-06-06"]?.inputTokens == 50)
    #expect(result["2026-06-06"]?.sessionCount == 1)
}
