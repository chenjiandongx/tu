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

    let series = ModelTrendBuilder.series(rows: rows, axis: axis)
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
    let series = ModelTrendBuilder.series(rows: rows, axis: axis)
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
    let series = ModelTrendBuilder.series(rows: rows, axis: axis)
    #expect(series.count == 1)
    #expect(series[0].name == "Sonnet-4")
    #expect(series[0].values == [140, 60])
}

@Test func testSeriesIgnoresRowsOutsideAxis() {
    let axis = ["2026-06-01", "2026-06-02"]
    let rows: [String: [ModelUsage]] = [
        "2026-06-01": [model("m1", tokens: 100)],
        // Outside the axis — must not leak into totals.
        "2026-05-31": [model("m1", tokens: 999)]
    ]

    let series = ModelTrendBuilder.series(rows: rows, axis: axis)
    #expect(series[0].values == [100, 0])
}

@Test func testModelUsageValueForMetric() {
    let usage = model("m1", tokens: 42, requests: 7, costUSD: 0.5)
    #expect(usage.value(for: .totalTokens) == 42)
    #expect(usage.value(for: .requestCount) == 7)
    #expect(usage.value(for: .cost) == 500_000)
}

@Test func testSeriesActiveDayStats() {
    // Zero-fill days are excluded: min stays at the smallest active day.
    let sparse = TrendSeries(name: "M", isOther: false, values: [0, 100, 300, 0, 200])
    #expect(sparse.activeDayStats.min == 100)
    #expect(sparse.activeDayStats.max == 300)
    #expect(sparse.activeDayStats.mean == 200)

    // Single active day collapses all three to the same value.
    let single = TrendSeries(name: "M", isOther: false, values: [0, 0, 55])
    #expect(single.activeDayStats == (55, 55, 55))

    // Mean rounds to nearest int; all-zero is the degenerate fallback.
    let rounding = TrendSeries(name: "M", isOther: false, values: [1, 2])
    #expect(rounding.activeDayStats.mean == 2)  // 1.5 → 2 (school rounding)
    let dead = TrendSeries(name: "M", isOther: false, values: [0, 0])
    #expect(dead.activeDayStats == (0, 0, 0))
}
