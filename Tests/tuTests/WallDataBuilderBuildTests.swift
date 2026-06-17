import Testing
import Foundation
@testable import tu

private let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

private func makeUsage(
    date: String,
    input: Int = 100,
    output: Int = 10,
    cacheCreation: Int = 0,
    cacheRead: Int = 0,
    requestCount: Int = 0,
    sessions: Set<String> = ["s1"],
    models: Set<String> = ["m1"],
    projects: Set<String> = ["/a"]
) -> DailyUsage {
    DailyUsage(
        date: date,
        inputTokens: input,
        outputTokens: output,
        cacheCreationTokens: cacheCreation,
        cacheReadTokens: cacheRead,
        totalTokens: input + output + cacheCreation + cacheRead,
        sessionCount: sessions.count,
        requestCount: requestCount,
        activeHours: 0,
        sessions: sessions,
        models: models,
        projects: projects,
        perAgentBreakdown: [:]
    )
}

private func todayString() -> String {
    dateFormatter.string(from: Date.now)
}

private func daysAgo(_ n: Int) -> String {
    let cal = Calendar(identifier: .gregorian)
    let d = cal.date(byAdding: .day, value: -n, to: Date.now)!
    return dateFormatter.string(from: d)
}

@Test func testBuildEmptyInputReturnsEmptyWallData() {
    let builder = WallDataBuilder()
    let result = builder.build(dailyUsage: [:], metric: .totalTokens)
    #expect(result.days.isEmpty)
    #expect(result.summary.totalTokens == 0)
    #expect(result.projects.isEmpty)
    #expect(result.models.isEmpty)
}

@Test func testBuildSingleDay() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-05": makeUsage(date: "2026-06-05", input: 1000, output: 100)
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)

    let june5 = result.days.first { $0.date == "2026-06-05" }
    #expect(june5 != nil)
    #expect(june5?.value == 1100)
    #expect(june5?.level == 4) // single non-zero value gets level 4
    #expect(result.summary.totalTokens == 1100)
}

@Test func testBuildMultipleDaysClassification() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", input: 10, output: 1),
        "2026-06-02": makeUsage(date: "2026-06-02", input: 50, output: 5),
        "2026-06-03": makeUsage(date: "2026-06-03", input: 200, output: 20),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)

    let d1 = result.days.first { $0.date == "2026-06-01" }
    let d2 = result.days.first { $0.date == "2026-06-02" }
    let d3 = result.days.first { $0.date == "2026-06-03" }
    #expect(d1?.level == 1) // 11 <= q1 (~33)
    #expect(d2?.level == 2) // 55 <= q2 (55)
    #expect(d3?.level == 4) // 220 > q3 (~137)
}

@Test func testBuildDateAlignmentToSundayStart() {
    let builder = WallDataBuilder()
    // 2026-06-04 is Thursday, preceding Sunday is 2026-05-31
    let data: [String: DailyUsage] = [
        "2026-06-04": makeUsage(date: "2026-06-04")
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.days.first?.date == "2026-05-31")
}

@Test func testBuildRangeAlwaysExtendsToToday() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-03": makeUsage(date: "2026-06-03")
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    let today = todayString()
    #expect(result.days.contains(where: { $0.date == today }))
}

@Test func testBuildSummaryActiveDaysExcludesEmpty() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", input: 100),
        "2026-06-02": DailyUsage.empty(date: "2026-06-02"),
        "2026-06-03": makeUsage(date: "2026-06-03", input: 50),
        "2026-06-04": DailyUsage.empty(date: "2026-06-04"),
        "2026-06-05": makeUsage(date: "2026-06-05", input: 200),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    // Empty days are filtered from totals; the three non-empty days sum to 380
    // ((100+10) + (50+10) + (200+10)).
    #expect(result.summary.totalTokens == 380)
}

@Test func testBuildSummarySplitsThirtyDayTotalsFromAllTimeStreak() {
    let builder = WallDataBuilder()
    let cal = Calendar(identifier: .gregorian)

    // 10-day streak ending 45 days ago (outside the 30d window).
    let streakEnd = cal.date(byAdding: .day, value: -45, to: Date.now)!
    var data: [String: DailyUsage] = [:]
    for i in 0..<10 {
        let d = dateFormatter.string(from: cal.date(byAdding: .day, value: -i, to: streakEnd)!)
        data[d] = makeUsage(date: d, input: 1000)
    }
    // 5-day streak ending today (all within the 30d window). Distinct token value
    // so the filter is observable through totalTokens.
    for n in 0..<5 {
        let d = daysAgo(n)
        data[d] = makeUsage(date: d, input: 100)
    }

    let bounds = TimeRange.lastThirtyDays.dateBounds()!
    let result = builder.build(
        dailyUsage: data,
        metric: .totalTokens,
        summaryDateRange: bounds
    )

    // Summary totals only include the 5 recent in-window days (5 * 110 = 550).
    #expect(result.summary.totalTokens == 550)
    // Streak uses the full all-time active set; the older 10-day run is the longest.
    #expect(result.summary.longestStreak == 10)
    // Current streak walks back from today; 5 consecutive in-window days.
    #expect(result.summary.currentStreak == 5)
}

@Test func testBuildSummaryTotals() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", input: 100, output: 10, sessions: ["s1"]),
        "2026-06-02": makeUsage(date: "2026-06-02", input: 200, output: 20, sessions: ["s2", "s3"]),
        "2026-06-03": makeUsage(date: "2026-06-03", input: 300, output: 30, sessions: ["s4", "s5", "s6"]),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.summary.totalTokens == (110 + 220 + 330))
    #expect(result.summary.totalRequests == 0)
}

@Test func testBuildLongestStreak() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01"),
        "2026-06-02": makeUsage(date: "2026-06-02"),
        "2026-06-03": makeUsage(date: "2026-06-03"),
        "2026-06-07": makeUsage(date: "2026-06-07"),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.summary.longestStreak == 3)
}

@Test func testBuildLongestStreakBroken() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01"),
        "2026-06-03": makeUsage(date: "2026-06-03"),
        "2026-06-05": makeUsage(date: "2026-06-05"),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.summary.longestStreak == 1)
}

@Test func testBuildCurrentStreakActive() {
    let builder = WallDataBuilder()
    let today = todayString()
    let yesterday = daysAgo(1)
    let twoDaysAgo = daysAgo(2)
    let data: [String: DailyUsage] = [
        twoDaysAgo: makeUsage(date: twoDaysAgo),
        yesterday: makeUsage(date: yesterday),
        today: makeUsage(date: today),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.summary.currentStreak == 3)
}

@Test func testBuildCurrentStreakZeroWhenNoRecentActivity() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-01-01": makeUsage(date: "2026-01-01"),
        "2026-01-02": makeUsage(date: "2026-01-02"),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.summary.currentStreak == 0)
}

@Test func testBuildCollectsUniqueSortedProjects() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", projects: ["/a", "/b"]),
        "2026-06-02": makeUsage(date: "2026-06-02", projects: ["/a", "/c"]),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.projects == ["/a", "/b", "/c"])
}

@Test func testBuildCollectsUniqueSortedModels() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", models: ["sonnet", "opus"]),
        "2026-06-02": makeUsage(date: "2026-06-02", models: ["sonnet", "haiku"]),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    #expect(result.models == ["haiku", "opus", "sonnet"])
}

@Test func testBuildGapDaysFilledWithEmptyUsage() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", input: 100),
        "2026-06-05": makeUsage(date: "2026-06-05", input: 200),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)

    for date in ["2026-06-02", "2026-06-03", "2026-06-04"] {
        let day = result.days.first { $0.date == date }
        #expect(day != nil)
        #expect(day?.value == 0)
        #expect(day?.level == 0)
    }
}

@Test func testBuildWithTotalTokensMetric() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-05": makeUsage(date: "2026-06-05", cacheCreation: 75, cacheRead: 25),
    ]
    let result = builder.build(dailyUsage: data, metric: .totalTokens)
    let day = result.days.first { $0.date == "2026-06-05" }
    #expect(day?.value == 210)
}

@Test func testBuildExplicitDateRange() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-05": makeUsage(date: "2026-06-05"),
    ]
    let result = builder.build(
        dailyUsage: data,
        metric: .totalTokens,
        dateRange: ("2026-06-01", "2026-06-10")
    )
    // Start should align to Sunday on or before June 1
    // June 1, 2026 is a Monday, so Sunday before is May 31
    #expect(result.days.first?.date == "2026-05-31")
    // End extends to at least today (rangeLast = max("2026-06-10", "2026-06-05", today))
    #expect(result.days.contains(where: { $0.date == "2026-06-01" }))
}

@Test func testBuildWithRequestCountMetric() {
    let builder = WallDataBuilder()
    let data: [String: DailyUsage] = [
        "2026-06-01": makeUsage(date: "2026-06-01", requestCount: 5),
        "2026-06-02": makeUsage(date: "2026-06-02", requestCount: 15),
        "2026-06-03": makeUsage(date: "2026-06-03", requestCount: 25),
    ]
    let result = builder.build(dailyUsage: data, metric: .requestCount)

    let d1 = result.days.first { $0.date == "2026-06-01" }
    let d2 = result.days.first { $0.date == "2026-06-02" }
    let d3 = result.days.first { $0.date == "2026-06-03" }
    #expect(d1?.value == 5)
    #expect(d2?.value == 15)
    #expect(d3?.value == 25)
    #expect(result.summary.totalRequests == 45)
}

@Test func testEnumerateDatesEndBeforeStartReturnsEmpty() {
    let builder = WallDataBuilder()
    // 2026-06-10 aligns back to Sunday 2026-06-07, which is past end (2026-06-01).
    let result = builder.enumerateDates(from: "2026-06-10", to: "2026-06-01")
    #expect(result.isEmpty)
}

@Test func testEnumerateDatesSingleDayRange() {
    let builder = WallDataBuilder()
    // 2026-06-05 is a Friday; Sunday on-or-before is 2026-05-31.
    let result = builder.enumerateDates(from: "2026-06-05", to: "2026-06-05")
    #expect(result.first == "2026-05-31")
    #expect(result.last == "2026-06-05")
    #expect(result.count == 6)
}

@Test func testEnumerateDatesCrossesMonthBoundary() {
    let builder = WallDataBuilder()
    // 2026-01-30 is a Friday; Sunday on-or-before is 2026-01-25.
    let result = builder.enumerateDates(from: "2026-01-30", to: "2026-02-02")
    #expect(result.first == "2026-01-25")
    for date in ["2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02"] {
        #expect(result.contains(date))
    }
}

@Test func testEnumerateDatesCrossesYearBoundary() {
    let builder = WallDataBuilder()
    // 2025-12-30 is a Tuesday; Sunday on-or-before is 2025-12-28.
    let result = builder.enumerateDates(from: "2025-12-30", to: "2026-01-02")
    #expect(result.first == "2025-12-28")
    for date in ["2025-12-30", "2025-12-31", "2026-01-01", "2026-01-02"] {
        #expect(result.contains(date))
    }
}
