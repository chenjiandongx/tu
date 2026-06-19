import Testing
@testable import tu

// MARK: - DailyUsage

@Test func testDailyUsageIsEmptyWhenZeroTokensAndZeroSessions() {
    let usage = DailyUsage.empty(date: "2026-06-05")
    #expect(usage.isEmpty == true)
}

@Test func testDailyUsageIsNotEmptyWithTokens() {
    var usage = DailyUsage.empty(date: "2026-06-05")
    usage.totalTokens = 1
    #expect(usage.isEmpty == false)
}

@Test func testDailyUsageIsNotEmptyWithSessions() {
    var usage = DailyUsage.empty(date: "2026-06-05")
    usage.sessionCount = 1
    #expect(usage.isEmpty == false)
}

// MARK: - ProjectUsage

@Test func testProjectUsageDisplayNameIsLastPathComponent() {
    let usage = ProjectUsage.empty(path: "/Users/dev/projects/myapp")
    #expect(usage.displayName == "myapp")
}

@Test func testProjectUsageDisambiguatedNameIsParentSlashChild() {
    let usage = ProjectUsage.empty(path: "/Users/dev/projects/myapp")
    #expect(usage.disambiguatedName == "projects/myapp")
}
