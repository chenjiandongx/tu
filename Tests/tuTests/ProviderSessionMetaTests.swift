import Testing
import Foundation
import SQLite3
@testable import tu

// Provider-level coverage for parseSessionMeta: turns raw provider files
// (JSONL for Claude/Codex, SQLite for OpenCode) into SessionMeta rows.

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private func writeFile(_ dir: URL, name: String, content: String) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}

// MARK: - Claude Code

@Test func testClaudeCodeParsesAiTitle() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Real shape from ~/.claude/projects/**/*.jsonl: only type/aiTitle/sessionId.
    // No timestamp field — verify the scanner uses file mtime as capturedAt.
    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"claude-sonnet-4","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    {"type":"ai-title","aiTitle":"Refactor cache layer","sessionId":"s1"}
    """

    let fileURL = try writeFile(dir, name: "s1.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 42_000)])

    #expect(meta.count == 1)
    #expect(meta[0].sessionId == "s1")
    #expect(meta[0].agent == .claudeCode)
    #expect(meta[0].title == "Refactor cache layer")
    // capturedAt is the file mtime proxy (ai-title rows carry no timestamp).
    #expect(meta[0].capturedAt == 42_000)
}

@Test func testClaudeCodeSkipsEmptyAndWhitespaceTitles() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let jsonl = """
    {"type":"ai-title","aiTitle":"","sessionId":"empty"}
    {"type":"ai-title","aiTitle":"   ","sessionId":"ws"}
    {"type":"ai-title","aiTitle":"valid title","sessionId":"valid"}
    """

    let fileURL = try writeFile(dir, name: "s.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.count == 1)
    #expect(meta[0].sessionId == "valid")
    #expect(meta[0].title == "valid title")
}

@Test func testClaudeCodeLastLineWinsWithinFile() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Claude rewrites the title in place as the conversation evolves; the final
    // ai-title row in file order is the most recent one and should win.
    let jsonl = """
    {"type":"ai-title","aiTitle":"Initial title","sessionId":"s1"}
    {"type":"ai-title","aiTitle":"Refined title","sessionId":"s1"}
    {"type":"ai-title","aiTitle":"Final title","sessionId":"s1"}
    """

    let fileURL = try writeFile(dir, name: "s1.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.count == 1)
    #expect(meta[0].title == "Final title")
}

@Test func testClaudeCodeIgnoresAssistantRows() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Only ai-title rows are title sources; assistant/user rows must not contribute.
    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"m1","model":"claude-sonnet-4","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    {"type":"user","timestamp":"2026-06-05T12:01:00.000Z","sessionId":"s1"}
    """

    let fileURL = try writeFile(dir, name: "s1.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.isEmpty)
}

// MARK: - Codex

// Builds a temp ~/.codex-like layout: parent dir contains sessions/ and
// session_index.jsonl as siblings. Tests pass parent/sessions as
// sessionsBaseURL and let the provider derive the index URL from there.
private func makeCodexDir() -> URL {
    let parent = makeTempDir()
    let sessions = parent.appendingPathComponent("sessions", isDirectory: true)
    try? FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    return parent
}

private func nonExistentCodexArchive() -> URL {
    URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("no-codex-archive-\(UUID().uuidString)")
}

@Test func testCodexReadsSessionIndexAsAuthoritativeSource() async throws {
    let parent = makeCodexDir()
    defer { try? FileManager.default.removeItem(at: parent) }

    // Newer Codex no longer emits thread_name_updated events inside rollout
    // files; titles live in ~/.codex/session_index.jsonl as a flat index.
    let sessionId = "019da96f-9d23-7bc3-bbde-b3289f8697e6"
    let indexJSONL = """
    {"id":"\(sessionId)","thread_name":"撰写项目设计动机与痛点解决方案文档","updated_at":"2026-04-20T05:49:51.854744Z"}
    """

    _ = try writeFile(parent, name: "session_index.jsonl", content: indexJSONL)

    let provider = CodexProvider(
        sessionsBaseURL: parent.appendingPathComponent("sessions"),
        archivedSessionsBaseURL: nonExistentCodexArchive()
    )
    let meta = try await provider.parseSessionMeta([])

    #expect(meta.count == 1)
    #expect(meta[0].sessionId == sessionId)
    #expect(meta[0].agent == .codex)
    #expect(meta[0].title == "撰写项目设计动机与痛点解决方案文档")
    // Microsecond precision (.854744) must parse via ISO8601DateFormatter.withFractionalSeconds.
    #expect(meta[0].capturedAt > 1_770_000_000)
}

@Test func testCodexIndexOverridesLegacyRolloutTitle() async throws {
    let parent = makeCodexDir()
    defer { try? FileManager.default.removeItem(at: parent) }

    // Same session_id in both sources; index wins because it's the
    // authoritative current-Codex view of the thread name.
    let sessionId = "019da96f-9d23-7bc3-bbde-b3289f8697e6"
    let rolloutJSONL = """
    {"timestamp":"2026-05-07T02:00:00.000Z","type":"session_meta","payload":{"id":"\(sessionId)"}}
    {"timestamp":"2026-05-07T02:21:40.640Z","type":"event_msg","payload":{"type":"thread_name_updated","thread_id":"\(sessionId)","thread_name":"Stale rollout title"}}
    """
    let indexJSONL = """
    {"id":"\(sessionId)","thread_name":"Fresh index title","updated_at":"2026-06-19T07:01:14.008644Z"}
    """

    let sessionsDir = parent.appendingPathComponent("sessions")
    let fileURL = try writeFile(sessionsDir, name: "rollout-\(sessionId).jsonl", content: rolloutJSONL)
    _ = try writeFile(parent, name: "session_index.jsonl", content: indexJSONL)

    let provider = CodexProvider(
        sessionsBaseURL: sessionsDir,
        archivedSessionsBaseURL: nonExistentCodexArchive()
    )
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.count == 1)
    #expect(meta[0].title == "Fresh index title")
}

@Test func testCodexIndexMissingFallsBackToRolloutScan() async throws {
    let parent = makeCodexDir()
    defer { try? FileManager.default.removeItem(at: parent) }

    // Older Codex / pre-index sessions still get titles from rollout scan.
    // session_index.jsonl is absent in this fixture.
    let sessionId = "019dd379-6edc-7063-a4dc-fae5bc14a6b4"
    let jsonl = """
    {"timestamp":"2026-05-07T02:00:00.000Z","type":"session_meta","payload":{"id":"\(sessionId)","cwd":"/proj"}}
    {"timestamp":"2026-05-07T02:21:40.640Z","type":"event_msg","payload":{"type":"thread_name_updated","thread_id":"\(sessionId)","thread_name":"Data pipeline refactor"}}
    """

    let sessionsDir = parent.appendingPathComponent("sessions")
    let fileURL = try writeFile(sessionsDir, name: "rollout-\(sessionId).jsonl", content: jsonl)
    let provider = CodexProvider(
        sessionsBaseURL: sessionsDir,
        archivedSessionsBaseURL: nonExistentCodexArchive()
    )
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.count == 1)
    #expect(meta[0].title == "Data pipeline refactor")
}

@Test func testCodexSkipsIndexEntriesWithEmptyTitle() async throws {
    let parent = makeCodexDir()
    defer { try? FileManager.default.removeItem(at: parent) }

    let indexJSONL = """
    {"id":"ses_blank","thread_name":"","updated_at":"2026-04-20T05:49:51.854Z"}
    {"id":"ses_real","thread_name":"Real title","updated_at":"2026-04-20T05:49:51.854Z"}
    """

    _ = try writeFile(parent, name: "session_index.jsonl", content: indexJSONL)

    let provider = CodexProvider(
        sessionsBaseURL: parent.appendingPathComponent("sessions"),
        archivedSessionsBaseURL: nonExistentCodexArchive()
    )
    let meta = try await provider.parseSessionMeta([])

    #expect(meta.count == 1)
    #expect(meta[0].sessionId == "ses_real")
}

@Test func testCodexSkipsNonThreadNameUpdatedEventMsgs() async throws {
    let parent = makeCodexDir()
    defer { try? FileManager.default.removeItem(at: parent) }

    // Other event_msg types do NOT carry titles — only thread_name_updated does.
    // Pins the explicit payload.type filter (the index file is absent here).
    let sessionId = "abc"
    let jsonl = """
    {"timestamp":"2026-05-07T02:00:00.000Z","type":"session_meta","payload":{"id":"\(sessionId)"}}
    {"timestamp":"2026-05-07T02:01:00.000Z","type":"event_msg","payload":{"type":"token_count","thread_name":"should-be-ignored"}}
    """

    let sessionsDir = parent.appendingPathComponent("sessions")
    let fileURL = try writeFile(sessionsDir, name: "rollout-\(sessionId).jsonl", content: jsonl)
    let provider = CodexProvider(
        sessionsBaseURL: sessionsDir,
        archivedSessionsBaseURL: nonExistentCodexArchive()
    )
    let meta = try await provider.parseSessionMeta([(path: fileURL.path, mtime: 1)])

    #expect(meta.isEmpty)
}

// MARK: - OpenCode

private struct OpenCodeTitleFixtureSession {
    let id: String
    let title: String
    let timeUpdated: Int64
}

private func makeOpenCodeDBWithTitle(at dir: URL, sessions: [OpenCodeTitleFixtureSession]) throws -> URL {
    let dbURL = dir.appendingPathComponent("opencode.db")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else {
        throw NSError(domain: "ProviderSessionMetaTests", code: 1)
    }
    defer { sqlite3_close(db) }

    // Schema mirrored from a real ~/.local/share/opencode/opencode.db.
    sqlite3_exec(db, "CREATE TABLE session (id TEXT PRIMARY KEY, title TEXT NOT NULL, time_updated INTEGER NOT NULL)", nil, nil, nil)

    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "INSERT INTO session (id, title, time_updated) VALUES (?, ?, ?)", -1, &stmt, nil) == SQLITE_OK else {
        throw NSError(domain: "ProviderSessionMetaTests", code: 2)
    }
    defer { sqlite3_finalize(stmt) }
    for s in sessions {
        sqlite3_bind_text(stmt, 1, s.id, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 2, s.title, -1, sqliteTransient)
        sqlite3_bind_int64(stmt, 3, s.timeUpdated)
        sqlite3_step(stmt)
        sqlite3_reset(stmt)
    }
    return dbURL
}

@Test func testOpenCodeReadsSessionTitles() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    _ = try makeOpenCodeDBWithTitle(at: dir, sessions: [
        OpenCodeTitleFixtureSession(id: "ses_1", title: "Build landing page", timeUpdated: 1_780_000_000),
        OpenCodeTitleFixtureSession(id: "ses_2", title: "Fix auth flow", timeUpdated: 1_780_000_100)
    ])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let meta = try await provider.parseSessionMeta([])

    let byId = Dictionary(uniqueKeysWithValues: meta.map { ($0.sessionId, $0) })
    #expect(byId.count == 2)
    #expect(byId["ses_1"]?.title == "Build landing page")
    #expect(byId["ses_1"]?.capturedAt == 1_780_000_000)
    #expect(byId["ses_2"]?.title == "Fix auth flow")
}

@Test func testOpenCodeSkipsEmptyTitles() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // OpenCode session.title is NOT NULL but may be the empty string for
    // sessions Claude hasn't auto-titled yet. SQL WHERE title != '' filters them.
    _ = try makeOpenCodeDBWithTitle(at: dir, sessions: [
        OpenCodeTitleFixtureSession(id: "ses_blank", title: "", timeUpdated: 1),
        OpenCodeTitleFixtureSession(id: "ses_titled", title: "Real title", timeUpdated: 2)
    ])

    let provider = OpenCodeProvider(dataBaseURL: dir)
    let meta = try await provider.parseSessionMeta([])

    #expect(meta.count == 1)
    #expect(meta[0].sessionId == "ses_titled")
}
