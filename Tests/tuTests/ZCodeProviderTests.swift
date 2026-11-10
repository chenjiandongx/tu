import Foundation
import Testing
@testable import tu

@Test func testZCodeNormalizesUsageAndSession() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let row = ZCodeFixtureRow(
        id: "usage-1", sessionId: "sess-1", inputTokens: 1_000, outputTokens: 200,
        reasoningTokens: 50, cacheCreationTokens: 100, cacheReadTokens: 300
    )
    let session = ZCodeFixtureSession(id: "sess-1")
    let dbURL = try makeZCodeDB(at: dir, sessions: [session], rows: [row])
    let provider = ZCodeProvider(databaseURL: dbURL)

    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.count == 1)
    let message = try #require(messages.first)
    #expect(message.agent == .zcode)
    #expect(message.inputTokens == 600)
    #expect(message.outputTokens == 200)
    #expect(message.cacheCreationTokens == 100)
    #expect(message.cacheReadTokens == 300)
    #expect(message.model == "GLM-5.3")
    #expect(message.sessionId == "sess-1")
    #expect(message.projectPath == "/repos/zcode-project")
    #expect(message.dedupKey == "usage-1")
    #expect(message.filePath == dbURL.path)
    #expect(message.timestamp == 1_700_000_000)
    #expect(message.date == dateFormatter.string(from: Date(timeIntervalSince1970: 1_700_000_000)))
    #expect(message.hour == Calendar.current.component(.hour, from: Date(timeIntervalSince1970: 1_700_000_000)))

    let meta = try await provider.parseSessionMeta(provider.enumerateFiles())
    #expect(meta.count == 1)
    #expect(meta.first?.sessionId == "sess-1")
    #expect(meta.first?.agent == .zcode)
    #expect(meta.first?.title == "Fix usage parser")
    #expect(meta.first?.capturedAt == 1_700_000_010)
}

@Test func testZCodeFiltersStatusAndEmptyUsage() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let rows = [
        ZCodeFixtureRow(id: "running", sessionId: "s", status: "running"),
        ZCodeFixtureRow(
            id: "zero", sessionId: "s", inputTokens: 0, outputTokens: 0
        ),
        ZCodeFixtureRow(
            id: "error", sessionId: "s", querySource: "compact", status: "error",
            inputTokens: 8, outputTokens: 0
        ),
        ZCodeFixtureRow(
            id: "cancelled", sessionId: "s", querySource: "subagent", status: "cancelled",
            inputTokens: 0, outputTokens: 3
        ),
        ZCodeFixtureRow(id: "done", sessionId: "s")
    ]
    let dbURL = try makeZCodeDB(at: dir, rows: rows)
    let provider = ZCodeProvider(databaseURL: dbURL)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(Set(messages.map(\.dedupKey)) == Set(["error", "cancelled", "done"]))
}

@Test func testZCodeKeepsDistinctIdenticalRequests() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let rows = [
        ZCodeFixtureRow(id: "usage-a", sessionId: "s"),
        ZCodeFixtureRow(id: "usage-b", sessionId: "s")
    ]
    let dbURL = try makeZCodeDB(at: dir, rows: rows)
    let provider = ZCodeProvider(databaseURL: dbURL)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.count == 2)
    #expect(Set(messages.map(\.dedupKey)) == Set(["usage-a", "usage-b"]))
}

@Test func testZCodeUsesCacheBreakdownWhenInputMissing() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let row = ZCodeFixtureRow(
        id: "legacy-cache", sessionId: "s", inputTokens: 0, outputTokens: 5,
        cacheCreationTokens: 20, cacheReadTokens: 30
    )
    let dbURL = try makeZCodeDB(at: dir, rows: [row])
    let provider = ZCodeProvider(databaseURL: dbURL)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    let message = try #require(messages.first)
    #expect(message.inputTokens == 0)
    #expect(message.outputTokens == 5)
    #expect(message.cacheCreationTokens == 20)
    #expect(message.cacheReadTokens == 30)
}

@Test func testZCodeIncrementalUsesCompletedAt() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let since = 1_700_000_100
    let rows = [
        ZCodeFixtureRow(id: "old", sessionId: "s"),
        ZCodeFixtureRow(
            id: "late", sessionId: "s", status: "running",
            startedAt: 1_700_000_050_000, completedAt: nil
        ),
        ZCodeFixtureRow(
            id: "null-terminal", sessionId: "s", status: "error",
            startedAt: 1_700_000_060_000, completedAt: nil, inputTokens: 1, outputTokens: 0
        )
    ]
    let dbURL = try makeZCodeDB(at: dir, rows: rows)
    let provider = ZCodeProvider(databaseURL: dbURL)

    let initial = try await provider.parseFiles(provider.enumerateFiles())
    #expect(Set(initial.map(\.dedupKey)) == Set(["old", "null-terminal"]))
    #expect(try provider.parseIncremental(since: since).map(\.dedupKey) == ["null-terminal"])

    try executeZCodeSQL("""
        UPDATE model_usage
        SET status = 'completed', completed_at = \(Int64(since) * 1000)
        WHERE id = 'late'
        """, at: dbURL)
    let incremental = try provider.parseIncremental(since: since)
    #expect(Set(incremental.map(\.dedupKey)) == Set(["late", "null-terminal"]))
}

@Test func testZCodeWALMtimeInvalidatesEnumeration() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = try makeZCodeDB(at: dir, rows: [])
    let provider = ZCodeProvider(databaseURL: dbURL)
    let initialMtime = try #require(provider.enumerateFiles().first?.mtime)

    let walURL = try writeFile(dir, name: "db.sqlite-wal", content: "wal-change")
    let future = Date.now.addingTimeInterval(120)
    try FileManager.default.setAttributes([.modificationDate: future], ofItemAtPath: walURL.path)
    let files = provider.enumerateFiles()
    #expect(files.count == 1)
    #expect(files.first?.mtime == Int(future.timeIntervalSince1970))
    #expect(try #require(files.first?.mtime) > initialMtime)
}

@Test func testZCodeUnavailableAndLegacySchema() throws {
    let missingDir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: missingDir) }
    let missing = ZCodeProvider(databaseURL: missingDir.appendingPathComponent("missing.sqlite"))
    #expect(!missing.isAvailable)
    #expect(missing.enumerateFiles().isEmpty)
    #expect(try missing.parseIncremental(since: 0).isEmpty)

    let legacyDir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: legacyDir) }
    let legacyURL = legacyDir.appendingPathComponent("db.sqlite")
    try executeZCodeSQL("CREATE TABLE session (id TEXT)", at: legacyURL)
    let legacy = ZCodeProvider(databaseURL: legacyURL)
    #expect(try legacy.parseIncremental(since: 0).isEmpty)
}

@Test func testZCodeIncompatibleUsageSchemaThrows() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    try executeZCodeSQL("""
        CREATE TABLE session (id TEXT, directory TEXT, title TEXT, time_updated INTEGER);
        CREATE TABLE model_usage (id TEXT);
        """, at: dbURL)
    let provider = ZCodeProvider(databaseURL: dbURL)

    do {
        _ = try provider.parseIncremental(since: 0)
        Issue.record("Expected incompatible model_usage schema to throw")
    } catch {
        #expect(error.localizedDescription.contains("ZCode"))
    }
}
