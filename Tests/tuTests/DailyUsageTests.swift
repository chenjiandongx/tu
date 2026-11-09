import Foundation
import Testing
@testable import tu

@Test func testDailyUsageEmptyFactoryZeroesAllFields() {
    let usage = DailyUsage.empty(date: "2026-06-25")
    #expect(usage.date == "2026-06-25")
    #expect(usage.totalTokens == 0)
    #expect(usage.requestCount == 0)
    #expect(usage.activeHours == 0)
    #expect(usage.sessions.isEmpty)
    #expect(usage.models.isEmpty)
    #expect(usage.projects.isEmpty)
    #expect(usage.perAgentBreakdown.isEmpty)
}

@Test func testDailyUsageDefaultsCostToZero() {
    let usage = DailyUsage(
        date: "2026-06-25",
        inputTokens: 100, outputTokens: 50, cacheCreationTokens: 30, cacheReadTokens: 20,
        totalTokens: 200,
        sessionCount: 3, requestCount: 7, activeHours: 5,
        sessions: ["s1"], models: ["m1"], projects: ["/a"],
        perAgentBreakdown: [:]
    )
    #expect(usage.costUSD == 0)
}

@Test func testDailyUsageAgentDayUsageDefaultsCostToZero() {
    let agent = DailyUsage.AgentDayUsage(
        inputTokens: 1, outputTokens: 2, cacheCreationTokens: 3, cacheReadTokens: 4,
        totalTokens: 10, sessionCount: 1, requestCount: 1, activeHours: 1,
        models: ["m1"]
    )
    #expect(agent.costUSD == 0)
}

@Test func testDailyUsageCacheHitRate() {
    let usage = DailyUsage(
        date: "2026-11-08",
        inputTokens: 100, outputTokens: 1000, cacheCreationTokens: 200, cacheReadTokens: 700,
        totalTokens: 2000,
        sessionCount: 1, requestCount: 5, activeHours: 3,
        sessions: [], models: [], projects: [], perAgentBreakdown: [:]
    )
    #expect(usage.cacheHitRate == 0.7)
}

@Test func testDailyUsageAgentDayUsageCacheHitRateNilWithoutPromptTokens() {
    let agent = DailyUsage.AgentDayUsage(
        inputTokens: 0, outputTokens: 2, cacheCreationTokens: 0, cacheReadTokens: 0,
        totalTokens: 2, sessionCount: 1, requestCount: 1, activeHours: 1,
        models: []
    )
    #expect(agent.cacheHitRate == nil)
}
