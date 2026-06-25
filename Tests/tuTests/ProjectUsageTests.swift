import Foundation
import Testing
@testable import tu

@Test func testProjectUsageDisambiguatedNameStaticHandlesMultiplePaths() {
    // Exercises the static `disambiguatedName(_:)` directly across shapes the
    // instance-property test in ModelFactoryTests doesn't cover.
    #expect(ProjectUsage.disambiguatedName("/a/b/c") == "b/c")
    #expect(ProjectUsage.disambiguatedName("/Users/me/code/tu") == "code/tu")
}

@Test func testProjectUsageEmptyFactoryZeroesAllFields() {
    let usage = ProjectUsage.empty(path: "/some/path")
    #expect(usage.projectPath == "/some/path")
    #expect(usage.totalTokens == 0)
    #expect(usage.requestCount == 0)
    #expect(usage.sessionCount == 0)
    #expect(usage.sessions.isEmpty)
    #expect(usage.costUSD == 0)
}
