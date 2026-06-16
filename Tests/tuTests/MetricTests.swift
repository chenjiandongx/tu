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

@Test func testMetricValueForAgentDayUsage() {
    let usage = DailyUsage.AgentDayUsage(
        inputTokens: 80,
        outputTokens: 40,
        cacheCreationTokens: 10,
        cacheReadTokens: 15,
        totalTokens: 145,
        sessionCount: 2,
        requestCount: 5,
        activeHours: 0,
        models: ["m1"]
    )
    #expect(Metric.totalTokens.value(for: usage) == 145)
    #expect(Metric.requestCount.value(for: usage) == 5)
}

@Test func testMetricAllCasesReturnNonNegative() {
    let usage = makeTestDailyUsage()
    for metric in Metric.allCases {
        let value = metric.value(for: usage)
        #expect(value >= 0, "\(metric.rawValue) returned negative value: \(value)")
    }
}

@Test func testMetricCostScalesToMicroUSD() {
    var usage = makeTestDailyUsage()
    usage.costUSD = 12.3456
    #expect(Metric.cost.value(for: usage) == 12_345_600)
}

@Test func testMetricCostScalesToMicroUSDForAgentDayUsage() {
    var usage = DailyUsage.AgentDayUsage(
        inputTokens: 80, outputTokens: 40, cacheCreationTokens: 10, cacheReadTokens: 15,
        totalTokens: 145, sessionCount: 2, requestCount: 5, activeHours: 0, models: ["m1"]
    )
    usage.costUSD = 0.001
    #expect(Metric.cost.value(for: usage) == 1000)
}
