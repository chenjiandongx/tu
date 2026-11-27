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

// Mirrors Codex archived_sessions: a fresh file in enumerateFiles() must not
// light up the indicator when enumerateActiveFiles() excludes it.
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

@MainActor
@Test func testMonitorUsesZCodeWALActivity() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = try makeZCodeDB(at: dir, rows: [])
    try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(-3_600)], ofItemAtPath: dbURL.path
    )
    let monitor = AgentActivityMonitor(providers: [ZCodeProvider(databaseURL: dbURL)])
    defer { monitor.stopPolling() }

    await monitor.refresh()
    #expect(!monitor.isActive)

    _ = try writeFile(dir, name: "db.sqlite-wal", content: "recent-activity")
    await monitor.refresh()
    #expect(monitor.isActive)
}

@MainActor
@Test func testMonitorUsesAGYTranscriptActivity() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let transcriptURL = try makeAGYTranscript(at: dir, conversationId: "active-conv", lines: [])
    try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(-3_600)], ofItemAtPath: transcriptURL.path
    )
    let monitor = AgentActivityMonitor(providers: [AGYProvider(baseURL: dir)])
    defer { monitor.stopPolling() }

    await monitor.refresh()
    #expect(!monitor.isActive)

    try FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: transcriptURL.path)
    await monitor.refresh()
    #expect(monitor.isActive)
}

@MainActor
@Test(arguments: [false, true])
func testMonitorUsesDesktopTranscriptWithoutSummaryActivity(includeCLI: Bool) async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("cli")
    let desktop = dir.appendingPathComponent("desktop")
    let oldDate = Date.now.addingTimeInterval(-3_600)
    let transcript = try makeAGYTranscript(at: desktop, conversationId: "desktop", lines: [])
    try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: transcript.path)
    if includeCLI {
        let cliTranscript = try makeAGYTranscript(at: cli, conversationId: "cli", lines: [])
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: cliTranscript.path)
    }
    let monitor = AgentActivityMonitor(providers: [AGYProvider(baseURL: cli, desktopBaseURL: desktop)])
    monitor.stopPolling()
    try makeAGYSummariesDB(at: desktop, rows: [])
    try writeFile(desktop, name: "conversation_summaries.db-wal", content: "metadata-only")
    await monitor.refresh()
    #expect(!monitor.isActive)

    try FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: transcript.path)
    await monitor.refresh()
    #expect(monitor.isActive)

    try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: transcript.path)
    await monitor.refresh()
    #expect(!monitor.isActive)
}
