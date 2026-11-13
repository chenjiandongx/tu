import Foundation
import Testing
@testable import tu

@Test func testProjectTrendSeriesZeroFillsAcrossAxisGaps() {
    let series = ProjectTrendBuilder.series(
        daily: ["2026-06-01": 100, "2026-06-03": 300],
        axis: ["2026-06-01", "2026-06-02", "2026-06-03"]
    )
    #expect(series?.name == "Total")
    #expect(series?.isOther == false)
    #expect(series?.values == [100, 0, 300])
}

@Test func testProjectTrendSeriesIgnoresDatesOutsideAxis() {
    let series = ProjectTrendBuilder.series(
        daily: ["2026-06-01": 100, "2026-05-31": 999],
        axis: ["2026-06-01", "2026-06-02"]
    )
    #expect(series?.values == [100, 0])
}

@Test func testProjectTrendSeriesNilWhenNoActiveDays() {
    #expect(ProjectTrendBuilder.series(daily: [:], axis: ["2026-06-01", "2026-06-02"]) == nil)
    // Zero totals are absence of usage, not a zero line.
    #expect(ProjectTrendBuilder.series(daily: ["2026-06-01": 0], axis: ["2026-06-01", "2026-06-02"]) == nil)
    // Degenerate axis: not a chart.
    #expect(ProjectTrendBuilder.series(daily: ["2026-06-01": 5], axis: []) == nil)
}
