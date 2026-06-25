import Foundation
import Testing
@testable import tu

@Test func testProjectUsageDisambiguatedNameStaticHandlesMultiplePaths() {
    // Bare-path inputs (no trailing slash, multi-segment) for the static helper.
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
