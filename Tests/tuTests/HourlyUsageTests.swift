import Testing
@testable import tu

@Test func testHourlyUsageTotalTokensIsSumOfFourFields() {
    let usage = HourlyUsage(hour: 10, inputTokens: 100, outputTokens: 50, cacheCreationTokens: 30, cacheReadTokens: 20, requestCount: 3)
    #expect(usage.totalTokens == 200)
}

@Test func testHourlyUsageTotalTokensAllZero() {
    let usage = HourlyUsage.empty(hour: 5)
    #expect(usage.totalTokens == 0)
}

@Test func testHourlyUsageValueForRequestCount() {
    let usage = HourlyUsage(hour: 10, inputTokens: 100, outputTokens: 50, cacheCreationTokens: 30, cacheReadTokens: 20, requestCount: 3)
    #expect(usage.value(for: .requestCount) == 3)
}

@Test func testHourlyUsageEmptyFactory() {
    let usage = HourlyUsage.empty(hour: 14)
    #expect(usage.hour == 14)
    #expect(usage.inputTokens == 0)
    #expect(usage.outputTokens == 0)
    #expect(usage.cacheCreationTokens == 0)
    #expect(usage.cacheReadTokens == 0)
    #expect(usage.requestCount == 0)
}

@Test func testHourlyUsageValueForCostScalesToMicroUSD() {
    var usage = HourlyUsage(hour: 10, inputTokens: 100, outputTokens: 50,
                            cacheCreationTokens: 30, cacheReadTokens: 20, requestCount: 3)
    usage.costUSD = 1.5
    #expect(usage.value(for: .cost) == 1_500_000)
}
