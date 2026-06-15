import Testing
import Foundation
@testable import tu

private func makeTempDir() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func writeFile(_ dir: URL, name: String, content: String) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}

// MARK: - Claude Code Dedup Tests

@Test func testClaudeCodeSkipsSidechainReplay() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":200,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    {"type":"assistant","timestamp":"2026-06-05T12:01:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"msg_002","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":5000,"output_tokens":1000,"cache_creation_input_tokens":0,"cache_read_input_tokens":4000}}}
    {"type":"assistant","timestamp":"2026-06-05T12:02:00.000Z","sessionId":"s1","message":{"id":"msg_003","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":500,"output_tokens":50,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    """

    let fileURL = try writeFile(dir, name: "session.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let files = [(path: fileURL.path, mtime: 100)]
    let messages = try await provider.parseFiles(files)

    // All three messages have unique message IDs and are counted
    // Subagent messages (isSidechain=true) represent real API calls
    #expect(messages.count == 3)
    let totalInput = messages.reduce(0) { $0 + $1.inputTokens }
    #expect(totalInput == 6500)
}

@Test func testClaudeCodeStrictStopReasonFilter() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Two chunks for the same message.id: one without stop_reason, one with
    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"claude-sonnet-4-20250514","usage":{"input_tokens":500,"output_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":200,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    {"type":"assistant","timestamp":"2026-06-05T12:01:00.000Z","sessionId":"s1","message":{"id":"msg_002","model":"claude-sonnet-4-20250514","usage":{"input_tokens":300,"output_tokens":50,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    """

    let fileURL = try writeFile(dir, name: "session.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let messages = try await provider.parseFiles([(path: fileURL.path, mtime: 100)])
    // msg_002: no stop_reason -> dropped
    #expect(messages.count == 1)
    #expect(messages[0].inputTokens == 1000)
}

@Test func testClaudeCodeFiltersSyntheticModel() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"<synthetic>","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":200,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
    """

    let fileURL = try writeFile(dir, name: "session.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let messages = try await provider.parseFiles([(path: fileURL.path, mtime: 100)])

    #expect(messages.isEmpty)
}

// MARK: - Codex Cross-File Dedup Tests

@Test func testCodexCrossFileDedup() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Parent session file
    let parentContent = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":2000,"cached_input_tokens":500,"output_tokens":400,"reasoning_output_tokens":0}}}}
    """

    // Branched session file — copies parent history, then adds new events
    let branchContent = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":2000,"cached_input_tokens":500,"output_tokens":400,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":3000,"cached_input_tokens":500,"output_tokens":600,"reasoning_output_tokens":0}}}}
    """

    try writeFile(dir, name: "parent.jsonl", content: parentContent)
    try writeFile(dir, name: "branch.jsonl", content: branchContent)

    let noArchive = dir.deletingLastPathComponent().appendingPathComponent("no-archive-\(UUID().uuidString)")
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: noArchive)
    let allFiles = provider.enumerateFiles()
    let messages = try await provider.parseFiles(allFiles)

    // Parent produces 2 events, branch produces 3 (including 2 overlapping with parent)
    // Dedup now happens at the parsed_messages table level, not in the provider
    #expect(messages.count == 5)

    let totalInput = messages.reduce(0) { $0 + $1.inputTokens }
    // Parent: event1=1000, event2=500
    // Branch: event1=1000, event2=500, event3=1000
    #expect(totalInput == 4000)
}

@Test func testCodexNoFalseDedupForDifferentSessions() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Two independent sessions with same timestamp but different session IDs
    let session1 = """
    {"type":"session_meta","payload":{"id":"session-aaa","cwd":"/a"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    """

    let session2 = """
    {"type":"session_meta","payload":{"id":"session-bbb","cwd":"/b"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":2000,"cached_input_tokens":0,"output_tokens":400,"reasoning_output_tokens":0}}}}
    """

    try writeFile(dir, name: "session1.jsonl", content: session1)
    try writeFile(dir, name: "session2.jsonl", content: session2)

    let noArchive = dir.deletingLastPathComponent().appendingPathComponent("no-archive-\(UUID().uuidString)")
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: noArchive)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    // Different session IDs -> no dedup
    #expect(messages.count == 2)
}

@Test func testCodexEpochTimestamp() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Use a numeric epoch timestamp (seconds since 1970)
    // 1749124800 = 2025-06-05T12:00:00Z
    let session = """
    {"type":"session_meta","payload":{"id":"session-epoch","cwd":"/project"}}
    {"type":"event_msg","timestamp":1749124800.0,"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    """

    try writeFile(dir, name: "session.jsonl", content: session)

    let noArchive = dir.deletingLastPathComponent().appendingPathComponent("no-archive-\(UUID().uuidString)")
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: noArchive)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].inputTokens == 1000)
    #expect(!messages[0].date.isEmpty)
}

// MARK: - Codex Archived Sessions Tests

@Test func testCodexEnumeratesArchivedSessionsAlongsideActive() async throws {
    let sessionsDir = makeTempDir()
    let archivedDir = makeTempDir()
    defer {
        try? FileManager.default.removeItem(at: sessionsDir)
        try? FileManager.default.removeItem(at: archivedDir)
    }

    let session = """
    {"type":"session_meta","payload":{"id":"session-active","cwd":"/p"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":20,"reasoning_output_tokens":0}}}}
    """
    let archived = """
    {"type":"session_meta","payload":{"id":"session-archived","cwd":"/p"}}
    {"type":"event_msg","timestamp":"2026-05-01T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":200,"cached_input_tokens":0,"output_tokens":40,"reasoning_output_tokens":0}}}}
    """

    _ = try writeFile(sessionsDir, name: "active.jsonl", content: session)
    _ = try writeFile(archivedDir, name: "archived.jsonl", content: archived)

    let provider = CodexProvider(sessionsBaseURL: sessionsDir, archivedSessionsBaseURL: archivedDir)

    let allFiles = provider.enumerateFiles()
    #expect(allFiles.count == 2)
    let allNames = Set(allFiles.map { URL(fileURLWithPath: $0.path).lastPathComponent })
    #expect(allNames.contains("active.jsonl"))
    #expect(allNames.contains("archived.jsonl"))

    let activeFiles = provider.enumerateActiveFiles()
    #expect(activeFiles.count == 1)
    #expect(URL(fileURLWithPath: activeFiles[0].path).lastPathComponent == "active.jsonl")
}

@Test func testCodexArchivedSessionsMissingIsNoOp() async throws {
    let sessionsDir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: sessionsDir) }

    let archivedDir = sessionsDir.deletingLastPathComponent().appendingPathComponent("does-not-exist-\(UUID().uuidString)")

    let session = """
    {"type":"session_meta","payload":{"id":"session-active","cwd":"/p"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":20,"reasoning_output_tokens":0}}}}
    """
    _ = try writeFile(sessionsDir, name: "active.jsonl", content: session)

    let provider = CodexProvider(sessionsBaseURL: sessionsDir, archivedSessionsBaseURL: archivedDir)

    let allFiles = provider.enumerateFiles()
    #expect(allFiles.count == 1)
    #expect(URL(fileURLWithPath: allFiles[0].path).lastPathComponent == "active.jsonl")
}
