import Foundation
import Testing
@testable import tu

// Locks in two invariants of refreshLocal: error-message mapping for
// DecodingError/CocoaError, and per-provider isolation (one throwing provider
// does not abort its siblings or skip the final rebuilds).

private final class ThrowingMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true
    private let error: Error

    init(agent: Agent, error: Error) {
        self.agent = agent
        self.error = error
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        // Fixed mtime (not Date.now) so test runs are reproducible across CI ticks.
        [(path: "/mock.jsonl", mtime: 1_700_000_000)]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        throw error
    }
}

private final class StubProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true
    private let messages: [AssistantMessage]

    init(agent: Agent, messages: [AssistantMessage]) {
        self.agent = agent
        self.messages = messages
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        // Fixed mtime (not Date.now) so test runs are reproducible across CI ticks.
        [(path: "/mock.jsonl", mtime: 1_700_000_000)]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        messages
    }
}

// Files-on-disk view returns empty, simulating a user-deleted session file.
private final class EmptyFileProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true

    init(agent: Agent) {
        self.agent = agent
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] { [] }
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] { [] }
}

@Test @MainActor func testRefreshLocalMapsDecodingErrorToFriendlyMessage() async throws {
    let error = DecodingError.typeMismatch(
        String.self,
        .init(codingPath: [], debugDescription: "test")
    )
    let provider = ThrowingMockProvider(agent: .claudeCode, error: error)
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    // First failure stays off the UI (transient mid-write blips must not
    // flash a red banner); the same agent failing twice in a row surfaces.
    #expect(vm.errorMessage == nil)
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Failed to parse ClaudeCode logs")
}

@Test @MainActor func testRefreshLocalMapsCocoaErrorToFriendlyMessage() async throws {
    let provider = ThrowingMockProvider(agent: .codex, error: CocoaError(.fileReadNoSuchFile))
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    #expect(vm.errorMessage == nil)
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Could not read Codex log files")
}

@Test @MainActor func testRefreshLocalContinuesOnProviderFailure() async throws {
    let today = daysAgo(0)
    let codexMsg = AssistantMessage(
        agent: .codex,
        date: today,
        hour: 9,
        sessionId: "s1",
        projectPath: "/p",
        model: "gpt-5",
        inputTokens: 100,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: "codex-1",
        filePath: "/f",
        timestamp: 0
    )
    let claude = ThrowingMockProvider(
        agent: .claudeCode,
        error: DecodingError.typeMismatch(String.self, .init(codingPath: [], debugDescription: "test"))
    )
    let codex = StubProvider(agent: .codex, messages: [codexMsg])
    let vm = WallViewModel(providers: [claude, codex], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()

    // One failed refresh is silent; the successful provider's data still lands.
    #expect(vm.errorMessage == nil)
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Failed to parse ClaudeCode logs")
    let codexDay = vm.wallData?.days.first { $0.date == today }
    #expect(codexDay != nil)
    #expect(codexDay?.usage.inputTokens == 100)
}

// Pins the invariant: upstream session retention must not erase historical usage
// already parsed into tu's cache.
@Test @MainActor func testRefreshLocalRetainsUsageForDeletedFiles() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let historicalDate = daysAgo(90)
    let msg = AssistantMessage(
        agent: .claudeCode,
        date: historicalDate,
        hour: 9,
        sessionId: "s1",
        projectPath: "/p",
        model: "m1",
        inputTokens: 100,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: "del-1",
        filePath: "/deleted.jsonl",
        timestamp: 0
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/deleted.jsonl", mtime: 1000)],
        deletedFiles: [],
        newMessages: [msg],
        agent: .claudeCode,
        fullReplace: true
    )

    let vm = WallViewModel(providers: [EmptyFileProvider(agent: .claudeCode)], cache: cache)
    await vm.refreshLocal()

    let day = vm.wallData?.days.first { $0.date == historicalDate }
    #expect(day?.usage.inputTokens == 100)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).first?.inputTokens == 100)
}

@Test @MainActor func testZCodeRefreshPreservesHistoryAcrossIncrementalScans() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let nowMS = Int64(Date.now.timeIntervalSince1970 * 1000)
    let oldStart = nowMS - 90 * 86_400_000
    let rows = [
        ZCodeFixtureRow(
            id: "old", sessionId: "sess-1", startedAt: oldStart, completedAt: oldStart + 1_000,
            inputTokens: 100, outputTokens: 10
        ),
        ZCodeFixtureRow(
            id: "late", sessionId: "sess-1", status: "running",
            startedAt: nowMS - 60_000, completedAt: nil, inputTokens: 200, outputTokens: 30
        )
    ]
    let dbURL = try makeZCodeDB(
        at: dir, sessions: [ZCodeFixtureSession(id: "sess-1")], rows: rows
    )
    let cache = CacheStore(dbPath: ":memory:")
    let provider = ZCodeProvider(databaseURL: dbURL)
    let initialMtime = provider.enumerateFiles().first?.mtime
    let vm = WallViewModel(
        providers: [provider], cache: cache, fetchers: []
    )

    await vm.refreshLocal()
    #expect(vm.availableAgents == [.zcode])
    #expect(cache.modelUsage(agent: .zcode, dateRange: nil).first?.requestCount == 1)
    #expect(cache.modelUsage(agent: .zcode, dateRange: nil).first?.inputTokens == 100)

    // A future cursor-boundary timestamp keeps this row eligible for the next
    // incremental scan, exercising upsert rather than only insertion.
    let completedAt = nowMS + 60_000
    try executeZCodeSQL("""
        UPDATE model_usage SET status = 'completed', completed_at = \(completedAt) WHERE id = 'late';
        UPDATE session SET title = 'Renamed ZCode session', time_updated = \(completedAt) WHERE id = 'sess-1';
        """, at: dbURL)
    try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: dbURL.path
    )
    #expect(provider.enumerateFiles().first?.mtime != initialMtime)
    await vm.refreshLocal()

    var usage = try #require(cache.modelUsage(agent: .zcode, dateRange: nil).first)
    #expect(usage.requestCount == 2)
    #expect(usage.inputTokens == 300)
    #expect(usage.outputTokens == 40)
    let sessions = cache.sessionUsage(
        agent: .zcode, dateRange: nil, projectPath: "/repos/zcode-project"
    )
    #expect(sessions.first?.title == "Renamed ZCode session")

    // Simulate ZCode's 30-day pruning. The late row is reselected and upserted;
    // the cached historical row must survive even though its source is gone.
    try executeZCodeSQL("DELETE FROM model_usage WHERE id = 'old'", at: dbURL)
    try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(10)], ofItemAtPath: dbURL.path
    )
    await vm.refreshLocal()

    usage = try #require(cache.modelUsage(agent: .zcode, dateRange: nil).first)
    #expect(usage.requestCount == 2)
    #expect(usage.inputTokens == 300)
    #expect(usage.outputTokens == 40)
    #expect(vm.errorMessage == nil)
}

@Test @MainActor func testZCodeRefreshRetriesAfterSchemaFailure() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    try executeZCodeSQL("""
        CREATE TABLE session (id TEXT, directory TEXT, title TEXT, time_updated INTEGER);
        CREATE TABLE model_usage (id TEXT);
        """, at: dbURL)
    let originalMtime = dbURL.fileMtime
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(
        providers: [ZCodeProvider(databaseURL: dbURL)], cache: cache, fetchers: []
    )

    await vm.refreshLocal()
    #expect(vm.errorMessage == nil)
    #expect(cache.lastScanTime(agent: .zcode) == nil)
    await vm.refreshLocal()
    #expect(vm.errorMessage?.contains("ZCode") == true)

    try FileManager.default.removeItem(at: dbURL)
    _ = try makeZCodeDB(
        at: dir, sessions: [ZCodeFixtureSession(id: "sess-1")],
        rows: [ZCodeFixtureRow(id: "recovered", sessionId: "sess-1")]
    )
    try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: TimeInterval(originalMtime))],
        ofItemAtPath: dbURL.path
    )
    await vm.refreshLocal()

    #expect(vm.errorMessage == nil)
    #expect(cache.lastScanTime(agent: .zcode) != nil)
    #expect(cache.modelUsage(agent: .zcode, dateRange: nil).first?.requestCount == 1)
}

@Test @MainActor func testAGYRefreshAddsDesktopWithoutReplacingCLIHistory() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("cli")
    let desktop = dir.appendingPathComponent("desktop")
    let initialDate = Date.now.addingTimeInterval(-3_600)
    let cliTranscript = try makeAGYTranscript(at: cli, conversationId: "cli", lines: agyDemoLines)
    try FileManager.default.setAttributes([.modificationDate: initialDate], ofItemAtPath: cliTranscript.path)
    try makeAGYSummariesDB(at: cli, rows: [AGYFixtureSummary(conversationId: "cli", title: "CLI")])
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [AGYProvider(baseURL: cli, desktopBaseURL: desktop)], cache: cache, fetchers: [])
    await vm.refreshLocal()
    let cliUsage = try #require(cache.modelUsage(agent: .agy, dateRange: nil).first)
    #expect(cliUsage.requestCount == 2)

    let desktopTranscript = try makeAGYTranscript(at: desktop, conversationId: "desktop", lines: agyDemoLines)
    try FileManager.default.setAttributes([.modificationDate: initialDate], ofItemAtPath: desktopTranscript.path)
    let db = try makeAGYSummariesDB(at: desktop, rows: [
        AGYFixtureSummary(conversationId: "desktop", title: "Desktop", workspaceURIs: #"["file:///repos/desktop"]"#, appDataDir: "antigravity")
    ])
    try FileManager.default.setAttributes([.modificationDate: initialDate], ofItemAtPath: db.path)
    await vm.refreshLocal()
    await vm.refreshLocal()
    var usage = try #require(cache.modelUsage(agent: .agy, dateRange: nil).first)
    #expect(usage.requestCount == 4)
    #expect(usage.inputTokens == cliUsage.inputTokens * 2)
    #expect(cache.sessionUsage(agent: .agy, dateRange: nil, projectPath: "/repos/desktop").first?.title == "Desktop")
    #expect(cache.sessionUsage(agent: .agy, dateRange: nil, projectPath: "/repos/agy-demo").first?.title == "CLI")

    // Metadata-only refresh must read Desktop's index rather than the unchanged CLI index.
    try executeAGYSQL("UPDATE conversation_summaries SET title = 'Renamed Desktop', last_modified_time = '2026-11-28 00:00:00+00:00'", at: db)
    try FileManager.default.setAttributes([.modificationDate: initialDate.addingTimeInterval(10)], ofItemAtPath: db.path)
    await vm.refreshLocal()
    #expect(cache.sessionUsage(agent: .agy, dateRange: nil, projectPath: "/repos/desktop").first?.title == "Renamed Desktop")

    let line = makeAGYStepLine(
        stepIndex: 6, createdAt: "2026-11-27T05:00:00Z", model: "gemini-4-neon-high", inputTokens: 100, outputTokens: 20
    )
    try (agyDemoLines + [line]).joined(separator: "\n").write(to: desktopTranscript, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: initialDate.addingTimeInterval(20)], ofItemAtPath: desktopTranscript.path)
    await vm.refreshLocal()
    usage = try #require(cache.modelUsage(agent: .agy, dateRange: nil).first)
    #expect(usage.requestCount == 5)
    #expect(usage.inputTokens == cliUsage.inputTokens * 2 + 100)

    // Source pruning preserves already cached history, as it does for every agent.
    try FileManager.default.removeItem(at: cliTranscript)
    await vm.refreshLocal()
    await vm.refreshLocal()
    #expect(cache.modelUsage(agent: .agy, dateRange: nil).first?.requestCount == 5)
    #expect(cache.sessionUsage(agent: .agy, dateRange: nil, projectPath: "/repos/agy-demo").first?.title == "CLI")
    #expect(vm.errorMessage == nil)
}
