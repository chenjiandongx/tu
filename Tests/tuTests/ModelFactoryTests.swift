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

@Test func testDailyUsageEmptyFactory() {
    let usage = DailyUsage.empty(date: "2026-01-15")
    #expect(usage.date == "2026-01-15")
    #expect(usage.inputTokens == 0)
    #expect(usage.outputTokens == 0)
    #expect(usage.cacheCreationTokens == 0)
    #expect(usage.cacheReadTokens == 0)
    #expect(usage.totalTokens == 0)
    #expect(usage.sessionCount == 0)
    #expect(usage.requestCount == 0)
    #expect(usage.sessions.isEmpty)
    #expect(usage.models.isEmpty)
    #expect(usage.projects.isEmpty)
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

@Test func testProjectUsageEmptyFactoryZeroesAllFields() {
    let usage = ProjectUsage.empty(path: "/tmp/test")
    #expect(usage.inputTokens == 0)
    #expect(usage.outputTokens == 0)
    #expect(usage.cacheCreationTokens == 0)
    #expect(usage.cacheReadTokens == 0)
    #expect(usage.totalTokens == 0)
    #expect(usage.requestCount == 0)
    #expect(usage.sessionCount == 0)
    #expect(usage.sessions.isEmpty)
}
