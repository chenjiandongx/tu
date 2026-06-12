import Testing
@testable import tu

@Test func testDurationFormatterZero() {
    #expect(DurationFormatter.format(0) == "0s")
}

@Test func testDurationFormatterNegative() {
    #expect(DurationFormatter.format(-5) == "0s")
}

@Test func testDurationFormatterSeconds() {
    #expect(DurationFormatter.format(1) == "1s")
    #expect(DurationFormatter.format(45) == "45s")
    #expect(DurationFormatter.format(59) == "59s")
}

@Test func testDurationFormatterWholeMinutes() {
    #expect(DurationFormatter.format(60) == "1m")
    #expect(DurationFormatter.format(300) == "5m")
    #expect(DurationFormatter.format(3540) == "59m")
}

@Test func testDurationFormatterWholeHours() {
    #expect(DurationFormatter.format(3600) == "1h")
    #expect(DurationFormatter.format(7200) == "2h")
}

@Test func testDurationFormatterFractionalHours() {
    // 5400s = 1h 30m (has remainder)
    #expect(DurationFormatter.format(5400) == "1h 30m")
    // 9000s = 2h 30m
    #expect(DurationFormatter.format(9000) == "2h 30m")
}

@Test func testDurationFormatterDecimalHours() {
    // 3600 * 3.3 = 11880, but exact fractional: 3960s = 1.1h
    // 19800s = 5.5h → 5h 30m
    #expect(DurationFormatter.format(19800) == "5h 30m")
    // 3600 * 2 = 7200 exactly → "2h"
    #expect(DurationFormatter.format(7200) == "2h")
}

@Test func testDurationFormatterHoursWithMinutes() {
    // 4200s = 1h 10m
    #expect(DurationFormatter.format(4200) == "1h 10m")
    // 7380s = 2h 3m
    #expect(DurationFormatter.format(7380) == "2h 3m")
}
