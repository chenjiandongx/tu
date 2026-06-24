import Testing
@testable import tu

private func makeTestDailyUsage() -> DailyUsage {
    DailyUsage(
        date: "2026-06-05",
        inputTokens: 100,
        outputTokens: 50,
        cacheCreationTokens: 30,
        cacheReadTokens: 20,
        totalTokens: 200,
        sessionCount: 3,
        requestCount: 7,
        activeHours: 0,
        sessions: ["s1", "s2", "s3"],
        models: ["m1"],
        projects: ["/a"],
        perAgentBreakdown: [:]
    )
}

@Test func testMetricValueForDailyUsage() {
    let usage = makeTestDailyUsage()
    #expect(Metric.totalTokens.value(for: usage) == 200)
    #expect(Metric.requestCount.value(for: usage) == 7)
}

@Test func testMetricCostScalesToMicroUSD() {
    var usage = makeTestDailyUsage()
    usage.costUSD = 12.3456
    #expect(Metric.cost.value(for: usage) == 12_345_600)
}
