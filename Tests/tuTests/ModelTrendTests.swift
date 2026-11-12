import Foundation
import Testing
@testable import tu

private func model(_ name: String, tokens: Int, requests: Int = 1, costUSD: Double = 0) -> ModelUsage {
    ModelUsage(
        model: name,
        totalTokens: tokens,
        inputTokens: tokens,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        costUSD: costUSD,
        isPriced: true,
        requestCount: requests
    )
}

// MARK: - axisDays

@Test func testAxisDaysEnumeratesInclusively() {
    let days = ModelTrendBuilder.axisDays(
        bounds: (start: "2026-06-01", end: "2026-06-04"),
        rows: [:]
    )
    #expect(days == ["2026-06-01", "2026-06-02", "2026-06-03", "2026-06-04"])
}

@Test func testAxisDaysSingleDayIsEmpty() {
    #expect(ModelTrendBuilder.axisDays(bounds: (start: "2026-06-01", end: "2026-06-01"), rows: [:]) == [])
    #expect(ModelTrendBuilder.axisDays(bounds: (start: "2026-06-02", end: "2026-06-01"), rows: [:]) == [])
    #expect(ModelTrendBuilder.axisDays(bounds: (start: "bogus", end: "2026-06-02"), rows: [:]) == [])
}

@Test func testAxisDaysNilBoundsDerivesFromRows() {
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [model("m1", tokens: 10)],
        "2026-06-05": [model("m1", tokens: 20)]
    ]
    // Densifies across gaps: 01..05 even though 02-04 have no rows.
    #expect(ModelTrendBuilder.axisDays(bounds: nil, rows: rows) == [
        "2026-06-01", "2026-06-02", "2026-06-03", "2026-06-04", "2026-06-05"
    ])

    // A single active day under nil bounds is degenerate → empty.
    let single: [String: [ModelUsage]] = ["2026-06-01": [model("m1", tokens: 10)]]
    #expect(ModelTrendBuilder.axisDays(bounds: nil, rows: single) == [])
}

@Test func testAxisDaysClampsLongSpansToRecentWindow() {
    let rows: [String: [ModelUsage]] = [
        "2020-01-01": [model("m1", tokens: 10)],
        "2026-06-10": [model("m1", tokens: 20)]
    ]
    let days = ModelTrendBuilder.axisDays(bounds: nil, rows: rows)
    #expect(days.count == ModelTrendBuilder.maxAxisDays)
    #expect(days.last == "2026-06-10")
    #expect(days.first == "2024-06-11")
}

// MARK: - series

@Test func testSeriesRanksTopModelsAndRollsOther() {
    let axis = ["2026-06-01", "2026-06-02", "2026-06-03"]
    // 7 models: m1..m5 by tokens desc, m6/m7 rolled into Other.
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [
            model("m1", tokens: 100),
            model("m2", tokens: 90),
            model("m3", tokens: 80),
            model("m4", tokens: 70),
            model("m5", tokens: 60),
            model("m6", tokens: 50),
            model("m7", tokens: 40)
        ],
        "2026-06-02": [
            model("m1", tokens: 10),
            model("m6", tokens: 5)
        ]
        // 2026-06-03 has no rows → every series reads 0 there.
    ]

    let series = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .totalTokens)
    #expect(series.count == 6)
    #expect(series.map(\.name) == ["M1", "M2", "M3", "M4", "M5", "Other"])
    #expect(series.map(\.isOther) == [false, false, false, false, false, true])
    #expect(series[0].values == [100, 10, 0])
    #expect(series[5].values == [90, 5, 0])  // m6 (50+5) + m7 (40) per day
}

@Test func testSeriesOmitsOtherWhenModelsFit() {
    let axis = ["2026-06-01", "2026-06-02"]
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [model("m1", tokens: 10), model("m2", tokens: 20)]
    ]
    let series = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .totalTokens)
    #expect(series.count == 2)
    #expect(series[0].name == "M2")
    #expect(series[0].values == [20, 0])
    #expect(series[1].name == "M1")
    #expect(series[1].values == [10, 0])
}

// Raw variants that collapse to one friendly name (date suffix, provider
// prefix) must merge into a single series — duplicate series names would
// collide in the legend's ForEach identity.
@Test func testSeriesMergesRawVariantsWithSameFriendlyName() {
    let axis = ["2026-06-01", "2026-06-02"]
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [
            model("claude-sonnet-4-20250514", tokens: 100),
            model("claude-sonnet-4", tokens: 40)
        ],
        "2026-06-02": [
            model("anthropic/claude-sonnet-4-20250514", tokens: 60)
        ]
    ]
    let series = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .totalTokens)
    #expect(series.count == 1)
    #expect(series[0].name == "Sonnet-4")
    #expect(series[0].values == [140, 60])
}

@Test func testSeriesMetricSlicingAndRowScoping() {
    let axis = ["2026-06-01", "2026-06-02"]
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [model("m1", tokens: 100, requests: 3, costUSD: 1.5)],
        // Outside the axis — must not leak into totals.
        "2026-05-31": [model("m1", tokens: 999)]
    ]

    let byRequests = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .requestCount)
    #expect(byRequests[0].values == [3, 0])

    let byCost = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .cost)
    #expect(byCost[0].values == [1_500_000, 0])
}

@Test func testModelUsageValueForMetric() {
    let usage = model("m1", tokens: 42, requests: 7, costUSD: 0.5)
    #expect(usage.value(for: .totalTokens) == 42)
    #expect(usage.value(for: .requestCount) == 7)
    #expect(usage.value(for: .cost) == 500_000)
}

@Test func testSeriesActiveDayStats() {
    // Zero-fill days are excluded: min stays at the smallest active day.
    let sparse = ModelTrendSeries(name: "M", isOther: false, values: [0, 100, 300, 0, 200])
    #expect(sparse.activeDayStats.min == 100)
    #expect(sparse.activeDayStats.max == 300)
    #expect(sparse.activeDayStats.mean == 200)

    // Single active day collapses all three to the same value.
    let single = ModelTrendSeries(name: "M", isOther: false, values: [0, 0, 55])
    #expect(single.activeDayStats == (55, 55, 55))

    // Mean rounds to nearest int; all-zero is the degenerate fallback.
    let rounding = ModelTrendSeries(name: "M", isOther: false, values: [1, 2])
    #expect(rounding.activeDayStats.mean == 2)  // 1.5 → 2 (school rounding)
    let dead = ModelTrendSeries(name: "M", isOther: false, values: [0, 0])
    #expect(dead.activeDayStats == (0, 0, 0))
}

// MARK: - xLabelPlan

@Test func testXLabelPlanDenseSpansUseDayLabels() {
    // 7 days → stride 1 → a label every day.
    let week = ModelTrendBuilder.axisDays(bounds: (start: "2026-06-01", end: "2026-06-07"), rows: [:])
    let weekPlan = ModelTrendBuilder.xLabelPlan(dates: week)
    #expect(weekPlan.map(\.index) == [0, 1, 2, 3, 4, 5, 6])
    #expect(weekPlan.map(\.label).first == "6/1")

    // 30 days → stride ceil(30/13) = 3 → every third day.
    let month = ModelTrendBuilder.axisDays(bounds: (start: "2026-06-01", end: "2026-06-30"), rows: [:])
    let monthPlan = ModelTrendBuilder.xLabelPlan(dates: month)
    #expect(monthPlan.map(\.index) == [0, 3, 6, 9, 12, 15, 18, 21, 24, 27])
    #expect(monthPlan.map(\.label) == ["6/1", "6/4", "6/7", "6/10", "6/13", "6/16", "6/19", "6/22", "6/25", "6/28"])
}

@Test func testXLabelPlanLongSpansUseMonthLabels() {
    // 200 days from March 2025 → month mode. 2026-01 gets a year suffix.
    let long = ModelTrendBuilder.axisDays(bounds: (start: "2025-03-10", end: "2025-09-25"), rows: [:])
    #expect(long.count == 200)
    let plan = ModelTrendBuilder.xLabelPlan(dates: long)
    #expect(plan.count <= 13)
    #expect(plan.first?.label == "Mar")
    #expect(plan.map(\.label).contains("Sep"))
}

@Test func testXLabelPlanJanuaryCarriesYear() {
    // 2026-01-01 mid-axis: month mode triggers (stride 7 for 92 days... use 200d window).
    let long = ModelTrendBuilder.axisDays(bounds: (start: "2025-06-01", end: "2026-06-01"), rows: [:])
    let plan = ModelTrendBuilder.xLabelPlan(dates: long)
    #expect(plan.map(\.label).contains("Jan 26"))
}

@Test func testXLabelPlanDegenerateIsEmpty() {
    #expect(ModelTrendBuilder.xLabelPlan(dates: ["2026-06-01"]) == [])
    #expect(ModelTrendBuilder.xLabelPlan(dates: []) == [])
}
