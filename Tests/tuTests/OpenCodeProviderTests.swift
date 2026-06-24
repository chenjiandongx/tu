import Testing
import Foundation
import SQLite3
@testable import tu

// SQLITE_TRANSIENT: same sentinel the production CacheStore uses to make SQLite copy bound text.
// Without it, Swift String's temporary UTF-8 buffer may be released before sqlite3_step reads it.
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private struct OpenCodeFixtureSession {
    let id: String
    let directory: String
}

private struct OpenCodeFixtureRow {
    let id: String
    let sessionId: String
    let data: String
    let updatedAt: Int64
}

// Builds an opencode.db fixture with the session/message schema OpenCodeProvider
// queries. Mirrors the raw-SQLite seed pattern from CacheStoreTests.swift.
private func makeOpenCodeDB(at dir: URL,
                            sessions: [OpenCodeFixtureSession] = [],
                            messages: [OpenCodeFixtureRow]) throws -> URL {
    let dbURL = dir.appendingPathComponent("opencode.db")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else {
        throw NSError(domain: "OpenCodeProviderTests", code: 1)
    }
    defer { sqlite3_close(db) }

    sqlite3_exec(db, "CREATE TABLE session (id TEXT PRIMARY KEY, directory TEXT)", nil, nil, nil)
    // Schema mirrored from a real ~/.local/share/opencode/opencode.db — keep
    // this in lockstep with upstream. A prior version of this fixture used
    // `updated_at`, matching a buggy production query; tests stayed green
    // while production silently dropped OpenCode messages on incremental scans.
    sqlite3_exec(db, "CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, data TEXT, time_updated INTEGER)", nil, nil, nil)

    var sessionStmt: OpaquePointer?
    if sqlite3_prepare_v2(db, "INSERT INTO session (id, directory) VALUES (?, ?)", -1, &sessionStmt, nil) == SQLITE_OK {
        defer { sqlite3_finalize(sessionStmt) }
        for s in sessions {
            sqlite3_bind_text(sessionStmt, 1, s.id, -1, sqliteTransient)
            sqlite3_bind_text(sessionStmt, 2, s.directory, -1, sqliteTransient)
            sqlite3_step(sessionStmt)
            sqlite3_reset(sessionStmt)
        }
    }

    var msgStmt: OpaquePointer?
    if sqlite3_prepare_v2(db, "INSERT INTO message (id, session_id, data, time_updated) VALUES (?, ?, ?, ?)", -1, &msgStmt, nil) == SQLITE_OK {
        defer { sqlite3_finalize(msgStmt) }
        for m in messages {
            sqlite3_bind_text(msgStmt, 1, m.id, -1, sqliteTransient)
            sqlite3_bind_text(msgStmt, 2, m.sessionId, -1, sqliteTransient)
            sqlite3_bind_text(msgStmt, 3, m.data, -1, sqliteTransient)
            sqlite3_bind_int64(msgStmt, 4, m.updatedAt)
            sqlite3_step(msgStmt)
            sqlite3_reset(msgStmt)
        }
    }

    return dbURL
}

private func assistantRow(id: String, sessionId: String, modelID: String,
                          input: Int, output: Int, reasoning: Int = 0,
                          cacheRead: Int = 0, cacheWrite: Int = 0,
                          createdAt: String = "2026-06-05T12:00:00.000Z",
                          completedAt: String? = "2026-06-05T12:00:00.000Z",
                          role: String = "assistant",
                          updatedAt: Int64 = 100) -> OpenCodeFixtureRow {
    // Omit the `completed` key entirely when nil. The provider's guard
    // `time?["completed"] != nil` catches missing keys but treats JSON null
    // (NSNull) as non-nil, so an explicit null would pass through. Production
    // opencode.db omits the key while a response is in progress.
    let completedJSON = completedAt.map { ",\"completed\":\"\($0)\"" } ?? ""
    let data = """
    {"role":\"\(role)","time":{"created":\"\(createdAt)"\(completedJSON)},"tokens":{"input":\(input),"output":\(output),"reasoning":\(reasoning),"cache":{"read":\(cacheRead),"write":\(cacheWrite)}},"modelID":\"\(modelID)"}
    """
    return OpenCodeFixtureRow(id: id, sessionId: sessionId, data: data, updatedAt: updatedAt)
}

@Test func testOpenCodeParsesAssistantMessages() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let createdAt = "2026-06-05T12:00:00.000Z"
    let row = assistantRow(id: "msg1", sessionId: "s1",
                           modelID: "claude-sonnet-4-20250514",
                           input: 1000, output: 200,
                           cacheRead: 100, cacheWrite: 50,
                           createdAt: createdAt)
    _ = try makeOpenCodeDB(at: dir, messages: [row])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    let m = messages[0]
    #expect(m.agent == .openCode)
    #expect(m.inputTokens == 1000)
    #expect(m.outputTokens == 200)
    #expect(m.cacheReadTokens == 100)
    #expect(m.cacheCreationTokens == 50)
    #expect(m.model == "claude-sonnet-4-20250514")
    #expect(m.dedupKey == "msg1")
    #expect(m.date == "2026-06-05")
    // dateAndHour uses Calendar.current, so the hour is timezone-dependent.
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let expectedHour = Calendar.current.component(.hour, from: formatter.date(from: createdAt)!)
    #expect(m.hour == expectedHour)
}

@Test func testOpenCodeFiltersUserRole() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let rows = [
        assistantRow(id: "msg1", sessionId: "s1", modelID: "m", input: 100, output: 10),
        assistantRow(id: "msg2", sessionId: "s1", modelID: "m", input: 200, output: 20, role: "user")
    ]
    _ = try makeOpenCodeDB(at: dir, messages: rows)

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].dedupKey == "msg1")
    #expect(messages[0].inputTokens == 100)
}

@Test func testOpenCodeFiltersIncompleteMessages() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // assistant with time.completed = null — should be filtered
    let row = assistantRow(id: "msg1", sessionId: "s1", modelID: "m",
                           input: 100, output: 10, completedAt: nil)
    _ = try makeOpenCodeDB(at: dir, messages: [row])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.isEmpty)
}

@Test func testOpenCodeFoldsReasoningIntoOutput() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let row = assistantRow(id: "msg1", sessionId: "s1", modelID: "m",
                           input: 1000, output: 100, reasoning: 50)
    _ = try makeOpenCodeDB(at: dir, messages: [row])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].outputTokens == 150)
}

@Test func testOpenCodeResolvesProjectPathFromSession() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let row = assistantRow(id: "msg1", sessionId: "sess-abc", modelID: "m",
                           input: 100, output: 10)
    _ = try makeOpenCodeDB(at: dir,
                           sessions: [OpenCodeFixtureSession(id: "sess-abc", directory: "/repos/project-x")],
                           messages: [row])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].projectPath == "/repos/project-x")
    #expect(messages[0].sessionId == "sess-abc")
}

@Test func testOpenCodeReopensDBWhenInodeChanges() async throws {
    // OpenCode rotates opencode.db on schema migration / VACUUM INTO, giving the
    // new file a different inode. SQLiteReadConnection must detect this and
    // reopen; otherwise reads would stick to the unlinked inode and silently
    // return stale data.
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let row1 = assistantRow(id: "msg1", sessionId: "s1", modelID: "m", input: 100, output: 10)
    _ = try makeOpenCodeDB(at: dir, messages: [row1])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let first = try await provider.parseFiles(provider.enumerateFiles())
    #expect(first.count == 1)
    #expect(first[0].dedupKey == "msg1")

    // Delete + recreate — recreating via a fresh makeOpenCodeDB gives a new inode
    // (FileSystem doesn't reuse inodes immediately after unlink).
    let dbURL = dir.appendingPathComponent("opencode.db")
    try? FileManager.default.removeItem(at: dbURL)
    try? FileManager.default.removeItem(at: dir.appendingPathComponent("opencode.db-wal"))
    try? FileManager.default.removeItem(at: dir.appendingPathComponent("opencode.db-shm"))

    let row2 = assistantRow(id: "msg2", sessionId: "s1", modelID: "m", input: 200, output: 20)
    _ = try makeOpenCodeDB(at: dir, messages: [row2])

    let second = try await provider.parseFiles(provider.enumerateFiles())
    #expect(second.count == 1)
    #expect(second[0].dedupKey == "msg2")
    #expect(second[0].inputTokens == 200)
}

@Test func testOpenCodeParseIncrementalSinceFilter() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Production units: message.time_updated is milliseconds (matches the real
    // opencode.db schema), and `since` arrives in seconds (file_scan_log.scanned_at
    // is set via Date.now.timeIntervalSince1970). The provider must convert before
    // binding or the WHERE silently matches every row.
    let rows = [
        assistantRow(id: "old", sessionId: "s1", modelID: "m", input: 100, output: 10, updatedAt: 1_000_000),
        assistantRow(id: "new", sessionId: "s1", modelID: "m", input: 200, output: 20, updatedAt: 2_000_000)
    ]
    _ = try makeOpenCodeDB(at: dir, messages: rows)

    let provider = OpenCodeProvider(dataBaseURL: dir)

    let allMessages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(allMessages.count == 2)

    // since=1500 seconds → 1_500_000 ms after conversion → only the 2_000_000 row matches.
    let sinceMessages = try provider.parseIncremental(since: 1500)
    #expect(sinceMessages.count == 1)
    #expect(sinceMessages[0].dedupKey == "new")
    #expect(sinceMessages[0].inputTokens == 200)
}

@Test func testOpenCodeFiltersZeroTokenMessages() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let row = assistantRow(id: "msg1", sessionId: "s1", modelID: "m",
                           input: 0, output: 0)
    _ = try makeOpenCodeDB(at: dir, messages: [row])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.isEmpty)
}
