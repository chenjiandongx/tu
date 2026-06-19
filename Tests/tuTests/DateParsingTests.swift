import Testing
import Foundation
@testable import tu

private func makeFormatters() -> (full: ISO8601DateFormatter, basic: ISO8601DateFormatter) {
    let full = ISO8601DateFormatter()
    full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let basic = ISO8601DateFormatter()
    basic.formatOptions = [.withInternetDateTime]
    return (full, basic)
}

@Test func testParseTimestampFullISO8601() {
    let fmt = makeFormatters()
    let result = parseTimestamp("2026-06-05T12:00:00.000Z", formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    #expect(result?.timestamp == 1_780_660_800.0)
}

@Test func testParseTimestampBasicISO8601() {
    let fmt = makeFormatters()
    let result = parseTimestamp("2026-06-05T12:00:00Z", formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    #expect(result?.timestamp == 1_780_660_800.0)
}

@Test func testParseTimestampDoubleSeconds() {
    let fmt = makeFormatters()
    let result = parseTimestamp(1749124800.0, formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    #expect(result?.date.isEmpty == false)
    #expect(result?.timestamp == 1749124800.0)
}

@Test func testParseTimestampDoubleMilliseconds() {
    let fmt = makeFormatters()
    let result = parseTimestamp(1749124800000.0, formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    let secondsResult = parseTimestamp(1749124800.0, formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result?.date == secondsResult?.date)
    #expect(result?.timestamp == secondsResult?.timestamp)
}

@Test func testParseTimestampIntSeconds() {
    let fmt = makeFormatters()
    let result = parseTimestamp(Int(1749124800), formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    #expect(result?.date.isEmpty == false)
    #expect(result?.timestamp == 1749124800.0)
}

@Test func testParseTimestampIntMilliseconds() {
    let fmt = makeFormatters()
    let result = parseTimestamp(Int(1749124800000), formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result != nil)
    let secondsResult = parseTimestamp(Int(1749124800), formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result?.date == secondsResult?.date)
    #expect(result?.timestamp == secondsResult?.timestamp)
}

@Test func testParseTimestampNilReturnsNil() {
    let fmt = makeFormatters()
    let result = parseTimestamp(nil, formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result == nil)
}

@Test func testParseTimestampInvalidStringReturnsNil() {
    let fmt = makeFormatters()
    let result = parseTimestamp("not-a-date", formatterFull: fmt.full, formatterBasic: fmt.basic)
    #expect(result == nil)
}
