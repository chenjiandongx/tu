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
    let now = Date.now
    let weekday = cal.component(.weekday, from: now) // 1=Sunday
    let thisSunday = cal.date(byAdding: .day, value: -(weekday - 1), to: now)!
    let expectedFirst = cal.date(byAdding: .weekOfYear, value: -3, to: thisSunday)! // 4-week window
    let expectedLast = cal.date(byAdding: .day, value: 6, to: thisSunday)!

    let result = WallDataBuilder.weekWindow(weekCount: 4)
    #expect(result.first == formatter.string(from: expectedFirst))
    #expect(result.last == formatter.string(from: expectedLast))
}
