import Testing
@testable import tu

@Test func testFormatCountRawNumber() {
    #expect(WallColors.formatCount(0) == "0")
    #expect(WallColors.formatCount(500) == "500")
    #expect(WallColors.formatCount(999) == "999")
}

@Test func testFormatCountThousands() {
    #expect(WallColors.formatCount(1000) == "1.00K")
    #expect(WallColors.formatCount(1500) == "1.50K")
}

@Test func testFormatCountMillions() {
    #expect(WallColors.formatCount(1_000_000) == "1.00M")
    #expect(WallColors.formatCount(2_500_000) == "2.50M")
}

@Test func testFormatCountBillions() {
    #expect(WallColors.formatCount(1_000_000_000) == "1.00B")
    #expect(WallColors.formatCount(3_700_000_000) == "3.70B")
}

@Test func testFormatTooltipDateWeekdayAndFormat() {
    // 2026-06-12 is a Friday, 2026-06-14 is a Sunday
    #expect(WallColors.formatTooltipDate("2026-06-12") == "Fri, Jun 12, 2026")
    #expect(WallColors.formatTooltipDate("2026-06-14") == "Sun, Jun 14, 2026")
}

@Test func testFormatTooltipDateInvalidFallback() {
    #expect(WallColors.formatTooltipDate("not-a-date") == "not-a-date")
    #expect(WallColors.formatTooltipDate("") == "")
}

@Test func testFormatMetricValueByMetric() {
    #expect(WallColors.formatMetricValue(1_200, metric: .totalTokens) == "1.20K tokens")
    #expect(WallColors.formatMetricValue(42, metric: .requestCount) == "42 requests")
    #expect(WallColors.formatMetricValue(1_200_000, metric: .cost) == "$1.20")
}

@Test func testFormatHitRate() {
    #expect(WallColors.formatHitRate(0.9498) == "94.98")
    #expect(WallColors.formatHitRate(1.0) == "100.00")
    #expect(WallColors.formatHitRate(0) == "0.00")
}

@Test func testFormatHitRateNilRendersEmDash() {
    #expect(WallColors.formatHitRate(nil) == "—")
}

@Test func testFormatAmountBareDecimals() {
    #expect(WallColors.formatAmount(8.42) == "8.42")
    #expect(WallColors.formatAmount(0) == "0.00")
}
