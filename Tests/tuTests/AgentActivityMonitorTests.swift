import Foundation
import Testing
@testable import tu

private struct MockProvider: AgentProvider {
    let agent: Agent = .claudeCode
    var isAvailable: Bool = true
    let files: [(path: String, mtime: Int)]
    func enumerateFiles() -> [(path: String, mtime: Int)] { files }
    func parseFiles(_: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] { [] }
}

@MainActor
@Test func testMonitorAllStale() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(files: [(path: "/a", mtime: now - 100)]),
        MockProvider(files: [(path: "/b", mtime: now - 200)])
    ])
    await monitor.refresh()
    #expect(monitor.isActive == false)
}

@MainActor
@Test func testMonitorOneFreshAmongStale() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(files: [(path: "/a", mtime: now - 100)]),
        MockProvider(files: [(path: "/b", mtime: now - 3)])
    ])
    await monitor.refresh()
    #expect(monitor.isActive == true)
}

@MainActor
@Test func testMonitorMultipleFresh() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(files: [(path: "/a", mtime: now - 2)]),
        MockProvider(files: [(path: "/b", mtime: now - 3)])
    ])
    await monitor.refresh()
    #expect(monitor.isActive == true)
}

@MainActor
@Test func testMonitorSkipsUnavailable() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(isAvailable: false, files: [(path: "/a", mtime: now)]),
        MockProvider(isAvailable: false, files: [(path: "/b", mtime: now)])
    ])
    await monitor.refresh()
    #expect(monitor.isActive == false)
}

@MainActor
@Test func testMonitorUnavailableIgnoredWhenFreshPresent() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(isAvailable: false, files: [(path: "/a", mtime: now)]),
        MockProvider(isAvailable: true, files: [(path: "/b", mtime: now - 5)])
    ])
    await monitor.refresh()
    #expect(monitor.isActive == true)
}

@MainActor
@Test func testMonitorStartPollingIdempotent() async {
    let monitor = AgentActivityMonitor(providers: [])
    monitor.startPolling()
    monitor.startPolling()
    monitor.stopPolling()
    #expect(Bool(true))  // smoke check: did not crash
}
