import Testing
import Foundation
@testable import tu

// Guaranteed-not-to-exist sibling path for the archivedSessionsBaseURL argument,
// so tests don't pick up the developer's real ~/.codex/archived_sessions.
private func nonExistentSibling(of dir: URL) -> URL {
    dir.deletingLastPathComponent().appendingPathComponent("no-archive-\(UUID().uuidString)")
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

@Test func testClaudeCodeSubagentModelFallbackUsesParentTimeline() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let projectDir = dir.appendingPathComponent("project", isDirectory: true)
    let subagentDir = projectDir
        .appendingPathComponent("s1", isDirectory: true)
        .appendingPathComponent("subagents", isDirectory: true)
    let orphanDir = projectDir
        .appendingPathComponent("s2", isDirectory: true)
        .appendingPathComponent("subagents", isDirectory: true)
    try FileManager.default.createDirectory(at: subagentDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: orphanDir, withIntermediateDirectories: true)

    let parentJSONL = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"p1","model":"k3.1-pro","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:06:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"p-side","model":"claude-opus-5","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:10:00.000Z","sessionId":"s1","message":{"id":"p2","model":"deepseek-flash","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    """
    _ = try writeFile(projectDir, name: "s1.jsonl", content: parentJSONL)

    let subagentJSONL = """
    {"type":"assistant","timestamp":"2026-06-05T11:59:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"s0","model":"unknown","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:05:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"s1","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:06:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"s-explicit","model":"claude-opus-5","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:07:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"s-sidechain-parent","model":"unknown","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    {"type":"assistant","timestamp":"2026-06-05T12:11:00.000Z","sessionId":"s1","isSidechain":true,"message":{"id":"s3","model":"unknown","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    """
    let subagentURL = try writeFile(subagentDir, name: "agent.jsonl", content: subagentJSONL)
    let orphanJSONL = """
    {"type":"assistant","timestamp":"2026-06-05T12:05:00.000Z","sessionId":"s2","isSidechain":true,"message":{"id":"orphan","model":"unknown","stop_reason":"end_turn","usage":{"input_tokens":100,"output_tokens":10}}}
    """
    let orphanURL = try writeFile(orphanDir, name: "agent.jsonl", content: orphanJSONL)

    let provider = ClaudeCodeProvider(projectsBaseURL: projectDir)
    // Only subagent files are scanned, matching an incremental update.
    let files = [(path: subagentURL.path, mtime: 100), (path: orphanURL.path, mtime: 100)]
    let messages = try await provider.parseFiles(files)
    let byID = Dictionary(uniqueKeysWithValues: messages.map { ($0.dedupKey, $0) })

    #expect(messages.count == 6)
    #expect(byID["s0"]?.model == "k3.1-pro")
    #expect(byID["s1"]?.model == "k3.1-pro")
    #expect(byID["s-explicit"]?.model == "claude-opus-5")
    #expect(byID["s-sidechain-parent"]?.model == "k3.1-pro")
    #expect(byID["s3"]?.model == "deepseek-flash")
    #expect(byID["orphan"]?.model == "unknown")

    let combined = try await provider.parseFilesAndMeta(
        messageFiles: [(path: subagentURL.path, mtime: 100)], metadataFiles: []
    )
    #expect(combined.messages.first { $0.dedupKey == "s3" }?.model == "deepseek-flash")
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

@Test func testClaudeCodeParserShapeGuards() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // (a) short noise line under the >30 floor — dropped by the byte guard
    // (b) well-formed assistant with input=0, output=0 — dropped by the token guard
    // (c) legal assistant line with NO trailing newline — emitted via the trailing-buffer flush
    let shortLine = "{\"a\":1}"
    // swiftlint:disable:next line_length
    let zeroTokenLine = "{\"type\":\"assistant\",\"timestamp\":\"2026-06-05T12:00:00.000Z\",\"sessionId\":\"s1\",\"message\":{\"id\":\"msg_zero\",\"model\":\"claude-sonnet-4-20250514\",\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":0,\"output_tokens\":0,\"cache_creation_input_tokens\":0,\"cache_read_input_tokens\":0}}}"
    // swiftlint:disable:next line_length
    let validNoTrailingNewline = "{\"type\":\"assistant\",\"timestamp\":\"2026-06-05T12:00:00.000Z\",\"sessionId\":\"s1\",\"message\":{\"id\":\"msg_ok\",\"model\":\"claude-sonnet-4-20250514\",\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":100,\"output_tokens\":10,\"cache_creation_input_tokens\":0,\"cache_read_input_tokens\":0}}}"

    let content = shortLine + "\n" + zeroTokenLine + "\n" + validNoTrailingNewline
    let fileURL = try writeFile(dir, name: "shapes.jsonl", content: content)

    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let messages = try await provider.parseFiles([(path: fileURL.path, mtime: 100)])

    #expect(messages.count == 1)
    #expect(messages[0].dedupKey == "msg_ok")
    #expect(messages[0].inputTokens == 100)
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

    _ = try writeFile(dir, name: "parent.jsonl", content: parentContent)
    _ = try writeFile(dir, name: "branch.jsonl", content: branchContent)

    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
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

    _ = try writeFile(dir, name: "session1.jsonl", content: session1)
    _ = try writeFile(dir, name: "session2.jsonl", content: session2)

    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    // Different session IDs -> no dedup
    #expect(messages.count == 2)
}

@Test func testCodexReviewSessionUsesParentModel() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let parentId = "11111111-1111-1111-1111-111111111111"
    let reviewId = "22222222-2222-2222-2222-222222222222"
    let parent = """
    {"type":"session_meta","payload":{"id":"\(parentId)","cwd":"/project"}}
    {"type":"turn_context","payload":{"model":"gpt-5.5","cwd":"/project"}}
    """
    let review = """
    {"type":"session_meta","payload":{"id":"\(reviewId)","parent_thread_id":"\(parentId)","cwd":"/project","thread_source":"subagent","source":{"subagent":{"other":"guardian"}}}}
    {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    """

    _ = try writeFile(dir, name: "rollout-2026-06-05T09-58-00-\(parentId).jsonl", content: parent)
    _ = try writeFile(dir, name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl", content: review)

    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].sessionId == reviewId)
    #expect(messages[0].model == "gpt-5.5")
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

    _ = try writeFile(dir, name: "session.jsonl", content: session)

    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].inputTokens == 1000)
    #expect(!messages[0].date.isEmpty)
}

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

    let archivedDir = nonExistentSibling(of: sessionsDir)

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

// MARK: - Codex Cumulative Delta Math

@Test func testCodexCumulativeDeltaOnCounterRegression() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Event 2's input counter (800) is LOWER than event 1's (1000) — simulates a
    // Codex restart mid-session. The max(0, deltaInput) guard must clamp to 0
    // instead of going negative and corrupting downstream aggregates.
    let session = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":800,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":0}}}}
    """

    _ = try writeFile(dir, name: "session.jsonl", content: session)
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    // Event 1 emits via the fresh branch; event 2 emits because deltaOutput=100>0.
    #expect(messages.count == 2)
    let deltaMsg = messages[1]
    // deltaInput = max(0, 800-1000) = 0 → inputTokens stays at 0 (not -200).
    #expect(deltaMsg.inputTokens == 0)
    #expect(deltaMsg.outputTokens == 100)
}

@Test func testCodexCachedDeltaClampedToInputDelta() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Event 2's cached counter jumps 0 → 2000 while input only moves 1000 → 1500
    // (deltaInput=500). The min(deltaCached, deltaInput) invariant must clamp
    // cacheRead to 500 so cached never exceeds input in a single delta.
    let session = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":0,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1500,"cached_input_tokens":2000,"output_tokens":0,"reasoning_output_tokens":0}}}}
    """

    _ = try writeFile(dir, name: "session.jsonl", content: session)
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 2)
    let deltaMsg = messages[1]
    #expect(deltaMsg.cacheReadTokens == 500) // clamped from raw 2000
    #expect(deltaMsg.inputTokens == 0)       // 500 - 500 = 0
}

@Test func testCodexReasoningFoldedIntoOutputDelta() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Codex tracks reasoning_output_tokens separately but they're billed/displayed
    // as output. The delta math must add reasoning delta to output delta.
    let session = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1500,"cached_input_tokens":0,"output_tokens":200,"reasoning_output_tokens":50}}}}
    """

    _ = try writeFile(dir, name: "session.jsonl", content: session)
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 2)
    let deltaMsg = messages[1]
    // deltaOutput = (200-100) + (50-0) = 150
    #expect(deltaMsg.outputTokens == 150)
}

// MARK: - Happy-path Token Totals

@Test func testClaudeCodeSumsAllFourTokenTypesAcrossMixedMessages() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Three assistant messages exercising all four token fields (existing
    // tests use only input/output — this pins cache_creation and cache_read
    // totals, which are the fields that drive cost computation downstream).
    let jsonl = """
    {"type":"assistant","timestamp":"2026-06-05T12:00:00.000Z","sessionId":"s1","message":{"id":"msg_001","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":100,"cache_creation_input_tokens":500,"cache_read_input_tokens":0}}}
    {"type":"assistant","timestamp":"2026-06-05T12:01:00.000Z","sessionId":"s1","message":{"id":"msg_002","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":1500,"output_tokens":200,"cache_creation_input_tokens":0,"cache_read_input_tokens":1200}}}
    {"type":"assistant","timestamp":"2026-06-05T12:02:00.000Z","sessionId":"s1","message":{"id":"msg_003","model":"claude-sonnet-4-20250514","stop_reason":"end_turn","usage":{"input_tokens":800,"output_tokens":80,"cache_creation_input_tokens":300,"cache_read_input_tokens":600}}}
    """

    let fileURL = try writeFile(dir, name: "session.jsonl", content: jsonl)
    let provider = ClaudeCodeProvider(projectsBaseURL: dir)
    let messages = try await provider.parseFiles([(path: fileURL.path, mtime: 100)])

    #expect(messages.count == 3)
    #expect(messages.reduce(0) { $0 + $1.inputTokens } == 3300)            // 1000 + 1500 + 800
    #expect(messages.reduce(0) { $0 + $1.outputTokens } == 380)            // 100 + 200 + 80
    #expect(messages.reduce(0) { $0 + $1.cacheCreationTokens } == 800)     // 500 + 0 + 300
    #expect(messages.reduce(0) { $0 + $1.cacheReadTokens } == 1800)        // 0 + 1200 + 600
}

@Test func testCodexDerivesDeltaTotalsAcrossThreeRounds() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Three cumulative token_count events; deltas must sum to a known total
    // across the full chain. Existing tests pin individual deltas; this pins
    // the running sum end-to-end (closer to how the UI aggregates per-day).
    let session = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":2500,"cached_input_tokens":500,"output_tokens":300,"reasoning_output_tokens":50}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":4500,"cached_input_tokens":800,"output_tokens":500,"reasoning_output_tokens":120}}}}
    """

    _ = try writeFile(dir, name: "session.jsonl", content: session)
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 3)

    // Round 1 (fresh branch, no prev): raw counters emitted as-is.
    //   inputTokens = 1000 - 0 (cachedInput) = 1000; outputTokens = 100 + 0 = 100; cacheRead = 0.
    // Round 2 delta: deltaInput=1500, deltaCached=min(500,1500)=500, deltaOutput=(300-100)+(50-0)=250.
    //   inputTokens = 1500 - 500 = 1000; outputTokens = 250; cacheRead = 500.
    // Round 3 delta: deltaInput=2000, deltaCached=min(300,2000)=300, deltaOutput=(500-300)+(120-50)=270.
    //   inputTokens = 2000 - 300 = 1700; outputTokens = 270; cacheRead = 300.
    let totalInput = messages.reduce(0) { $0 + $1.inputTokens }
    let totalOutput = messages.reduce(0) { $0 + $1.outputTokens }
    let totalCacheRead = messages.reduce(0) { $0 + $1.cacheReadTokens }
    #expect(totalInput == 3700)         // 1000 + 1000 + 1700
    #expect(totalOutput == 620)         // 100 + 250 + 270
    #expect(totalCacheRead == 800)      // 0 + 500 + 300
}

@Test func testCodexHeartbeatZeroDeltaNotEmitted() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Codex sometimes emits token_count events with identical cumulative
    // counters (heartbeat / no-progress tick). The parser must skip them so
    // request_count isn't inflated.
    let session = """
    {"type":"session_meta","payload":{"id":"session-abc","cwd":"/project"}}
    {"type":"event_msg","timestamp":"2026-06-05T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0}}}}
    {"type":"event_msg","timestamp":"2026-06-05T10:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0}}}}
    """

    _ = try writeFile(dir, name: "session.jsonl", content: session)
    let provider = CodexProvider(sessionsBaseURL: dir, archivedSessionsBaseURL: nonExistentSibling(of: dir))
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    // Only the first event emits; the second has zero delta and is dropped.
    #expect(messages.count == 1)
    #expect(messages[0].inputTokens == 1000)
}
