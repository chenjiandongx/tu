import Foundation
import Testing
@testable import tu

private struct MockProvider: AgentProvider {
    let agent: Agent = .claudeCode
    var isAvailable: Bool = true
    let files: [(path: String, mtime: Int)]
    let activeFiles: [(path: String, mtime: Int)]
    init(isAvailable: Bool = true,
         files: [(path: String, mtime: Int)],
         activeFiles: [(path: String, mtime: Int)]? = nil) {
        self.isAvailable = isAvailable
        self.files = files
        self.activeFiles = activeFiles ?? files
    }
    func enumerateFiles() -> [(path: String, mtime: Int)] { files }
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] { activeFiles }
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

// Locks the Phase 2 invariant: a fresh file in enumerateFiles() must not
// light up the indicator if enumerateActiveFiles() excludes it. Mirrors the
// Codex archived_sessions case where rename(2) bumps mtime to "now".
@MainActor
@Test func testMonitorIgnoresFreshFileExcludedFromActiveSet() async {
    let now = Int(Date.now.timeIntervalSince1970)
    let monitor = AgentActivityMonitor(providers: [
        MockProvider(
            files: [(path: "/archived", mtime: now)],
            activeFiles: []
        )
    ])
    await monitor.refresh()
    #expect(monitor.isActive == false)
}
