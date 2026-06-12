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
        activeTimeSeconds: 0,
        sessions: ["s1", "s2", "s3"],
        models: ["m1"],
        projects: ["/a"],
        perAgentBreakdown: [:]
    )
}

@Test func testMetricValueForDailyUsage() {
    let usage = makeTestDailyUsage()
    #expect(Metric.totalTokens.value(for: usage) == 200)
    #expect(Metric.inputTokens.value(for: usage) == 100)
    #expect(Metric.outputTokens.value(for: usage) == 50)
    #expect(Metric.cacheTokens.value(for: usage) == 50) // 30 + 20
    #expect(Metric.sessionCount.value(for: usage) == 3)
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
        activeTimeSeconds: 0,
        models: ["m1"]
    )
    #expect(Metric.totalTokens.value(for: usage) == 145)
    #expect(Metric.inputTokens.value(for: usage) == 80)
    #expect(Metric.outputTokens.value(for: usage) == 40)
    #expect(Metric.cacheTokens.value(for: usage) == 25) // 10 + 15
    #expect(Metric.sessionCount.value(for: usage) == 2)
    #expect(Metric.requestCount.value(for: usage) == 5)
}

@Test func testMetricAllCasesReturnNonNegative() {
    let usage = makeTestDailyUsage()
    for metric in Metric.allCases {
        let value = metric.value(for: usage)
        #expect(value >= 0, "\(metric.rawValue) returned negative value: \(value)")
    }
}
