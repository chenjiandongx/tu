import Foundation
import Testing
@testable import tu

@Test func testUsageSummaryEmptyFactoryAllZero() {
    let empty = UsageSummary.empty
    #expect(empty.totalTokens == 0)
    #expect(empty.totalRequests == 0)
    #expect(empty.totalActiveHours == 0)
    #expect(empty.totalCostUSD == 0)
    #expect(empty.longestStreak == 0)
    #expect(empty.currentStreak == 0)
}

@Test func testUsageSummaryConstructionPreservesFields() {
    let summary = UsageSummary(
        totalTokens: 1000,
        totalRequests: 50,
        totalActiveHours: 7,
        totalCostUSD: 2.5,
        longestStreak: 12,
        currentStreak: 3
    )
    #expect(summary.totalTokens == 1000)
    #expect(summary.totalRequests == 50)
    #expect(summary.totalActiveHours == 7)
    #expect(summary.totalCostUSD == 2.5)
    #expect(summary.longestStreak == 12)
    #expect(summary.currentStreak == 3)
}

@Test func testWallDataHoldsSummaryAndDays() {
    let data = WallData(days: [], metric: .totalTokens, summary: .empty)
    #expect(data.days.isEmpty)
    #expect(data.metric == .totalTokens)
    #expect(data.summary.totalTokens == 0)
}
