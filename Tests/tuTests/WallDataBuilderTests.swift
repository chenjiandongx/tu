import Foundation
import Testing
@testable import tu

@Test func testClassifyEmptyValues() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 0, 0])
    #expect(result == [0, 0, 0])
}

@Test func testClassifySingleValue() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 100, 0])
    #expect(result == [0, 4, 0])
}

@Test func testClassifyMultipleValues() {
    let builder = WallDataBuilder()
    // 8 non-zero values: [10, 20, 30, 40, 50, 60, 70, 80]
    // q1=25%, q2=50%, q3=75%
    let values = [0, 10, 20, 30, 40, 50, 60, 70, 80]
    let result = builder.classifyMetricValues(values)
    #expect(result[0] == 0) // zero stays level 0
    #expect(result[1] == 1) // 10 <= q1
    #expect(result[8] == 4) // 80 > q3
}

@Test func testWeekWindowReturnsSundayToSaturdaySpan() {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.locale = Locale(identifier: "en_US_POSIX")

    let cal = Calendar(identifier: .gregorian)
    let result = WallDataBuilder.weekWindow(weekCount: 4)

    // Pin weekdays independently of the production formula — guards against
    // symmetric regressions where both production and test use the same offset.
    let firstDate = formatter.date(from: result.first)!
    let lastDate = formatter.date(from: result.last)!
    #expect(cal.component(.weekday, from: firstDate) == 1) // Sunday
    #expect(cal.component(.weekday, from: lastDate) == 7) // Saturday

    // 4 columns span Sun→Sat of week 1 through Sat of week 4 = 27 days inclusive.
    let span = cal.dateComponents([.day], from: firstDate, to: lastDate).day
    #expect(span == 27)
}
