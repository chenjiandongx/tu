import Foundation
import SQLite3
import Testing
@testable import tu

struct ZCodeFixtureSession {
    let id: String
    var directory = "/repos/zcode-project"
    var title = "Fix usage parser"
    var timeUpdated: Int64 = 1_700_000_010_000
}

struct ZCodeFixtureRow {
    let id: String
    let sessionId: String
    var modelId = "GLM-5.3"
    var querySource = "main_turn"
    var status = "completed"
    var startedAt: Int64 = 1_700_000_000_000
    var completedAt: Int64? = 1_700_000_001_000
    var inputTokens = 100
    var outputTokens = 20
    var reasoningTokens = 0
    var cacheCreationTokens = 0
    var cacheReadTokens = 0
}

private func zcodeTestError() -> NSError {
    NSError(domain: "ZCodeProviderTests", code: 1)
}

private func executeZCodeSQL(_ sql: String, on db: OpaquePointer) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
        throw zcodeTestError()
    }
}

func executeZCodeSQL(_ sql: String, at dbURL: URL) throws {
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else { throw zcodeTestError() }
    defer { sqlite3_close(db) }
    try executeZCodeSQL(sql, on: db)
}

private func prepareZCodeStatement(_ sql: String, db: OpaquePointer) throws -> OpaquePointer {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
        throw zcodeTestError()
    }
    return stmt
}

// Builds the real table/column subset queried by ZCodeProvider using raw SQL,
// matching the upstream epoch-millisecond and token-normalization contracts.
func makeZCodeDB(
    at dir: URL,
    sessions: [ZCodeFixtureSession] = [],
    rows: [ZCodeFixtureRow]
) throws -> URL {
    let dbURL = dir.appendingPathComponent("db.sqlite")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else { throw zcodeTestError() }
    defer { sqlite3_close(db) }
    try executeZCodeSQL("""
        CREATE TABLE session (
            id TEXT PRIMARY KEY, directory TEXT, title TEXT, time_updated INTEGER
        );
        CREATE TABLE model_usage (
            id TEXT PRIMARY KEY, session_id TEXT, model_id TEXT, query_source TEXT,
            status TEXT, started_at INTEGER, completed_at INTEGER,
            input_tokens INTEGER, output_tokens INTEGER, reasoning_tokens INTEGER,
            cache_creation_input_tokens INTEGER, cache_read_input_tokens INTEGER,
            computed_total_tokens INTEGER
        );
        """, on: db)

    let sessionStmt = try prepareZCodeStatement(
        "INSERT INTO session VALUES (?, ?, ?, ?)", db: db
    )
    defer { sqlite3_finalize(sessionStmt) }
    for session in sessions {
        sqlite3_bind_text(sessionStmt, 1, session.id, -1, sqliteTransient)
        sqlite3_bind_text(sessionStmt, 2, session.directory, -1, sqliteTransient)
        sqlite3_bind_text(sessionStmt, 3, session.title, -1, sqliteTransient)
        sqlite3_bind_int64(sessionStmt, 4, session.timeUpdated)
        guard sqlite3_step(sessionStmt) == SQLITE_DONE else { throw zcodeTestError() }
        sqlite3_reset(sessionStmt)
    }

    let usageSQL = """
        INSERT INTO model_usage VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """
    let usageStmt = try prepareZCodeStatement(usageSQL, db: db)
    defer { sqlite3_finalize(usageStmt) }
    for row in rows {
        sqlite3_bind_text(usageStmt, 1, row.id, -1, sqliteTransient)
        sqlite3_bind_text(usageStmt, 2, row.sessionId, -1, sqliteTransient)
        sqlite3_bind_text(usageStmt, 3, row.modelId, -1, sqliteTransient)
        sqlite3_bind_text(usageStmt, 4, row.querySource, -1, sqliteTransient)
        sqlite3_bind_text(usageStmt, 5, row.status, -1, sqliteTransient)
        sqlite3_bind_int64(usageStmt, 6, row.startedAt)
        if let completedAt = row.completedAt {
            sqlite3_bind_int64(usageStmt, 7, completedAt)
        } else {
            sqlite3_bind_null(usageStmt, 7)
        }
        sqlite3_bind_int64(usageStmt, 8, Int64(row.inputTokens))
        sqlite3_bind_int64(usageStmt, 9, Int64(row.outputTokens))
        sqlite3_bind_int64(usageStmt, 10, Int64(row.reasoningTokens))
        sqlite3_bind_int64(usageStmt, 11, Int64(row.cacheCreationTokens))
        sqlite3_bind_int64(usageStmt, 12, Int64(row.cacheReadTokens))
        sqlite3_bind_int64(usageStmt, 13, Int64(row.inputTokens + row.outputTokens))
        guard sqlite3_step(usageStmt) == SQLITE_DONE else { throw zcodeTestError() }
        sqlite3_reset(usageStmt)
    }
    return dbURL
}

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
    #expect(message.inputTokens + message.outputTokens + message.cacheCreationTokens + message.cacheReadTokens == 1_200)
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
    let messages = try await ZCodeProvider(databaseURL: dbURL).parseFiles(
        ZCodeProvider(databaseURL: dbURL).enumerateFiles()
    )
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
