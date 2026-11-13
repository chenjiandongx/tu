import Foundation
import Testing
@testable import tu

@Test func testProjectUsageDisambiguatedNameStaticHandlesMultiplePaths() {
    #expect(ProjectUsage.disambiguatedName("/a/b/c") == "b/c")
    #expect(ProjectUsage.disambiguatedName("/Users/me/code/tu") == "code/tu")
}

@Test func testProjectUsageEmptyFactoryZeroesAllFields() {
    let usage = ProjectUsage.empty(path: "/some/path")
    #expect(usage.projectPath == "/some/path")
    #expect(usage.totalTokens == 0)
    #expect(usage.requestCount == 0)
    #expect(usage.sessionCount == 0)
    #expect(usage.sessions.isEmpty)
    #expect(usage.costUSD == 0)
}

// Pins projectDailyUsage SQL behavior: per-date aggregation over all four
// token columns, project / agent / date-range filtering. Drives CacheStore
// directly with AssistantMessage fixtures on :memory:, same as the
// sessionUsage tests.
private func makeMessage(
    agent: Agent = .claudeCode,
    date: String = "2026-06-05",
    sessionId: String,
    projectPath: String,
    dedupKey: String,
    inputTokens: Int = 100,
    outputTokens: Int = 0,
    cacheCreationTokens: Int = 0,
    cacheReadTokens: Int = 0,
    timestamp: Double
) -> AssistantMessage {
    AssistantMessage(
        agent: agent,
        date: date,
        hour: 0,
        sessionId: sessionId,
        projectPath: projectPath,
        model: "claude-sonnet-4",
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheCreationTokens: cacheCreationTokens,
        cacheReadTokens: cacheReadTokens,
        dedupKey: dedupKey,
        filePath: "/f",
        timestamp: timestamp
    )
}

@Test func testProjectDailyUsageAggregatesFourTokenColumnsPerDate() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "s1", projectPath: "/alpha", dedupKey: "a1",
                    inputTokens: 100, outputTokens: 20, cacheCreationTokens: 30,
                    cacheReadTokens: 50, timestamp: 1000),
        // Same date, same project → summed into the same day bucket.
        makeMessage(sessionId: "s1", projectPath: "/alpha", dedupKey: "a2",
                    inputTokens: 1, timestamp: 1100),
        // Other project → excluded.
        makeMessage(sessionId: "b1", projectPath: "/beta", dedupKey: "b1",
                    inputTokens: 999, timestamp: 1200),
        // Same project, different date → own bucket.
        makeMessage(date: "2026-06-07", sessionId: "s2", projectPath: "/alpha",
                    dedupKey: "a3", inputTokens: 10, timestamp: 2000)
    ])

    let daily = cache.projectDailyUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(daily == ["2026-06-05": 201, "2026-06-07": 10])
}

@Test func testProjectDailyUsageFiltersByAgentAndDateRange() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(date: "2026-06-01", sessionId: "c1", projectPath: "/alpha",
                    dedupKey: "c1", inputTokens: 10, timestamp: 1000),
        makeMessage(agent: .codex, date: "2026-06-02", sessionId: "x1",
                    projectPath: "/alpha", dedupKey: "x1", inputTokens: 20, timestamp: 2000),
        makeMessage(date: "2026-06-03", sessionId: "c2", projectPath: "/alpha",
                    dedupKey: "c2", inputTokens: 30, timestamp: 3000),
        makeMessage(date: "2026-06-10", sessionId: "c3", projectPath: "/alpha",
                    dedupKey: "c3", inputTokens: 40, timestamp: 4000)
    ])

    let byAgent = cache.projectDailyUsage(
        agent: .claudeCode, dateRange: nil, projectPath: "/alpha"
    )
    #expect(byAgent == ["2026-06-01": 10, "2026-06-03": 30, "2026-06-10": 40])

    // Range bounds are inclusive on both ends.
    let ranged = cache.projectDailyUsage(
        agent: nil,
        dateRange: (start: "2026-06-02", end: "2026-06-03"),
        projectPath: "/alpha"
    )
    #expect(ranged == ["2026-06-02": 20, "2026-06-03": 30])
}
