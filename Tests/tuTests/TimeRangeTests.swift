import Foundation
import Testing
@testable import tu

private let boundsFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

private let gregorian = Calendar(identifier: .gregorian)

@Test func testTimeRangeAllTimeHasNilBounds() {
    #expect(TimeRange.allTime.dateBounds() == nil)
}

@Test func testTimeRangeTodayBoundsEqualToday() {
    let bounds = TimeRange.today.dateBounds()
    let today = boundsFormatter.string(from: gregorian.startOfDay(for: Date.now))
    #expect(bounds?.start == today)
    #expect(bounds?.end == today)
}

@Test func testTimeRangeLastSevenDaysWindow() {
    let bounds = TimeRange.lastSevenDays.dateBounds()
    let now = Date.now
    let expectedEnd = boundsFormatter.string(from: gregorian.startOfDay(for: now))
    let expectedStart = gregorian.date(byAdding: .day, value: -6, to: gregorian.startOfDay(for: now))!
    #expect(bounds?.end == expectedEnd)
    #expect(bounds?.start == boundsFormatter.string(from: expectedStart))
}

@Test func testTimeRangeLastThirtyDaysWindow() {
    let bounds = TimeRange.lastThirtyDays.dateBounds()
    let now = Date.now
    let expectedEnd = boundsFormatter.string(from: gregorian.startOfDay(for: now))
    let expectedStart = gregorian.date(byAdding: .day, value: -29, to: gregorian.startOfDay(for: now))!
    #expect(bounds?.end == expectedEnd)
    #expect(bounds?.start == boundsFormatter.string(from: expectedStart))
}

@Test func testTimeRangeCustomUsesStartOfDay() {
    // Midday timestamps should be normalized to start-of-day in the bounds
    let cal = gregorian
    let startMidday = cal.date(bySettingHour: 13, minute: 30, second: 0, of: Date.now.addingTimeInterval(-86400 * 3))!
    let endMidday = cal.date(bySettingHour: 22, minute: 15, second: 0, of: Date.now)!

    let bounds = TimeRange.custom(start: startMidday, end: endMidday).dateBounds()
    #expect(bounds?.start == boundsFormatter.string(from: cal.startOfDay(for: startMidday)))
    #expect(bounds?.end == boundsFormatter.string(from: cal.startOfDay(for: endMidday)))
}

@Test func testTimeRangePresetsExcludeCustom() {
    let presets = TimeRange.presets
    #expect(presets.count == 4)
    #expect(presets.contains(.today))
    #expect(presets.contains(.lastSevenDays))
    #expect(presets.contains(.lastThirtyDays))
    #expect(presets.contains(.allTime))
    // None of the presets should be a custom case
    for preset in presets {
        if case .custom = preset { Issue.record("preset list should not include .custom") }
    }
}

@Test func testTimeRangeCustomDisplayName() {
    let cal = gregorian
    let start = cal.date(from: DateComponents(year: 2026, month: 3, day: 5))!
    let end = cal.date(from: DateComponents(year: 2026, month: 3, day: 12))!
    let name = TimeRange.custom(start: start, end: end).displayName
    #expect(name == "Mar 5 – Mar 12")
}
