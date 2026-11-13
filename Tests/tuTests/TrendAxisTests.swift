import Foundation
import Testing
@testable import tu

// MARK: - axisDays

@Test func testAxisDaysEnumeratesInclusively() {
    let days = TrendAxis.axisDays(
        bounds: (start: "2026-06-01", end: "2026-06-04"),
        rowDates: []
    )
    #expect(days == ["2026-06-01", "2026-06-02", "2026-06-03", "2026-06-04"])
}

@Test func testAxisDaysSingleDayIsEmpty() {
    #expect(TrendAxis.axisDays(bounds: (start: "2026-06-01", end: "2026-06-01"), rowDates: []) == [])
    #expect(TrendAxis.axisDays(bounds: (start: "2026-06-02", end: "2026-06-01"), rowDates: []) == [])
    #expect(TrendAxis.axisDays(bounds: (start: "bogus", end: "2026-06-02"), rowDates: []) == [])
}

@Test func testAxisDaysNilBoundsDerivesFromRowDates() {
    // Densifies across gaps: 01..05 even though 02-04 have no rows.
    #expect(TrendAxis.axisDays(bounds: nil, rowDates: ["2026-06-05", "2026-06-01"]) == [
        "2026-06-01", "2026-06-02", "2026-06-03", "2026-06-04", "2026-06-05"
    ])

    // A single active day under nil bounds is degenerate → empty.
    #expect(TrendAxis.axisDays(bounds: nil, rowDates: ["2026-06-01"]) == [])
}

@Test func testAxisDaysClampsLongSpansToRecentWindow() {
    let days = TrendAxis.axisDays(bounds: nil, rowDates: ["2020-01-01", "2026-06-10"])
    #expect(days.count == TrendAxis.maxAxisDays)
    #expect(days.last == "2026-06-10")
    #expect(days.first == "2024-06-11")
}

// MARK: - xLabelPlan

@Test func testXLabelPlanDenseSpansUseDayLabels() {
    // 7 days → stride 1 → a label every day.
    let week = TrendAxis.axisDays(bounds: (start: "2026-06-01", end: "2026-06-07"), rowDates: [])
    let weekPlan = TrendAxis.xLabelPlan(dates: week)
    #expect(weekPlan.map(\.index) == [0, 1, 2, 3, 4, 5, 6])
    #expect(weekPlan.map(\.label).first == "6/1")

    // 30 days → stride ceil(30/13) = 3 → every third day.
    let month = TrendAxis.axisDays(bounds: (start: "2026-06-01", end: "2026-06-30"), rowDates: [])
    let monthPlan = TrendAxis.xLabelPlan(dates: month)
    #expect(monthPlan.map(\.index) == [0, 3, 6, 9, 12, 15, 18, 21, 24, 27])
    #expect(monthPlan.map(\.label) == ["6/1", "6/4", "6/7", "6/10", "6/13", "6/16", "6/19", "6/22", "6/25", "6/28"])
}

@Test func testXLabelPlanLongSpansUseMonthLabels() {
    // 200 days from March 2025 → month mode. 2026-01 gets a year suffix.
    let long = TrendAxis.axisDays(bounds: (start: "2025-03-10", end: "2025-09-25"), rowDates: [])
    #expect(long.count == 200)
    let plan = TrendAxis.xLabelPlan(dates: long)
    #expect(plan.count <= 13)
    #expect(plan.first?.label == "Mar")
    #expect(plan.map(\.label).contains("Sep"))
}

@Test func testXLabelPlanJanuaryCarriesYear() {
    // 2026-01-01 mid-axis over a 366-day window: month mode, so Jan gets
    // the year suffix.
    let long = TrendAxis.axisDays(bounds: (start: "2025-06-01", end: "2026-06-01"), rowDates: [])
    let plan = TrendAxis.xLabelPlan(dates: long)
    #expect(plan.map(\.label).contains("Jan 26"))
}

@Test func testXLabelPlanDegenerateIsEmpty() {
    #expect(TrendAxis.xLabelPlan(dates: ["2026-06-01"]) == [])
    #expect(TrendAxis.xLabelPlan(dates: []) == [])
}
