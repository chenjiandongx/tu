import Testing
import Foundation
@testable import tu

// Writes a wire.jsonl fixture (and optional state.json) under
// wd_demo_abc123/session_<uuid>/agents/<agentId>/, mirroring the real
// ~/.kimi-code/sessions layout.
private func makeKimiSession(at base: URL,
                             sessionId: String,
                             agentId: String = "main",
                             stateJSON: String? = nil,
                             wireLines: [String]) throws {
    let agentDir = base.appendingPathComponent("wd_demo_abc123/\(sessionId)/agents/\(agentId)", isDirectory: true)
    try FileManager.default.createDirectory(at: agentDir, withIntermediateDirectories: true)
    try wireLines.joined(separator: "\n").data(using: .utf8)!
        .write(to: agentDir.appendingPathComponent("wire.jsonl"))
    if let stateJSON {
        let sessionDir = agentDir.deletingLastPathComponent().deletingLastPathComponent()
        try Data(stateJSON.utf8).write(to: sessionDir.appendingPathComponent("state.json"))
    }
}

// inputCacheRead omitted entirely when nil — upstream TokenUsage marks it
// optional and older records omit the key.
private func usageLine(model: String, input: Int, output: Int, cacheRead: Int? = nil,
                       cacheCreation: Int = 0, time: Int, scope: String = "turn") -> String {
    let cacheReadJSON = cacheRead.map { ",\"inputCacheRead\":\($0)" } ?? ""
    let head = "{\"type\":\"usage.record\",\"agentId\":\"main\",\"model\":\"\(model)\",\"usage\":"
    let usage = "{\"inputOther\":\(input),\"output\":\(output)\(cacheReadJSON),\"inputCacheCreation\":\(cacheCreation)}"
    let tail = ",\"usageScope\":\"\(scope)\",\"time\":\(time)}"
    return head + usage + tail
}

@Test func testKimiCodeParsesUsageRecords() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // 2026-06-05T12:00:00Z in epoch ms.
    let timeMs = 1_780_651_200_000
    try makeKimiSession(
        at: dir,
        sessionId: "session_6a6dcba5-9710",
        stateJSON: #"{"id":"session_6a6dcba5-9710","cwd":"/repos/project-x","title":"demo"}"#,
        wireLines: [
            #"{"type":"metadata","protocol_version":"1.5","created_at":1793203059070}"#,
            #"{"type":"agent.turn.started","agentId":"main","time":\#(timeMs)}"#,
            usageLine(model: "kimi-code/k3.1-pro", input: 6228, output: 497, cacheRead: 19712, time: timeMs),
            usageLine(model: "kimi-code/k3", input: 100, output: 10, time: timeMs + 1000)
        ]
    )
    // Sits at the base, one level above wd_* dirs — must never be swept in.
    try Data("{}".utf8).write(to: dir.appendingPathComponent("session_index.jsonl"))

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    #expect(provider.isAvailable)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 2)
    let m = messages.first { $0.model == "kimi-code/k3.1-pro" }!
    #expect(m.agent == .kimiCode)
    #expect(m.inputTokens == 6228)
    #expect(m.outputTokens == 497)
    #expect(m.cacheReadTokens == 19712)
    #expect(m.cacheCreationTokens == 0)
    #expect(m.sessionId == "6a6dcba5-9710")
    #expect(m.projectPath == "/repos/project-x")
    // dateAndHour uses Calendar.current, so date/hour are timezone-dependent;
    // derive expectations through the same helper.
    let expected = dateAndHour(from: Date(timeIntervalSince1970: Double(timeMs) / 1000))
    #expect(m.date == expected.date)
    #expect(m.hour == expected.hour)
    #expect(m.timestamp == Double(timeMs) / 1000)
}

@Test func testKimiCodeToleratesMissingCacheRead() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try makeKimiSession(
        at: dir,
        sessionId: "session_aaaa",
        wireLines: [usageLine(model: "kimi-code/k3", input: 50, output: 5, time: 1_780_651_200_000)]
    )

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].cacheReadTokens == 0)
}

@Test func testKimiCodeSkipsZeroUsageRecords() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try makeKimiSession(
        at: dir,
        sessionId: "session_aaaa",
        wireLines: [
            usageLine(model: "kimi-code/k3.1-pro", input: 0, output: 0, cacheRead: 0, time: 1_780_651_200_000),
            usageLine(model: "kimi-code/k3.1-pro", input: 10, output: 1, time: 1_780_651_200_100)
        ]
    )

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 1)
    #expect(messages[0].inputTokens == 10)
}

@Test func testKimiCodeSumsSubagentWires() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // Same session, same model, same token counts, same timestamp: only the
    // agentId in the dedup key keeps these two records distinct.
    let line = usageLine(model: "kimi-code/k3.1-pro", input: 42, output: 4, time: 1_780_651_200_000)
    try makeKimiSession(at: dir, sessionId: "session_aaaa", agentId: "main", wireLines: [line])
    try makeKimiSession(at: dir, sessionId: "session_aaaa", agentId: "researcher", wireLines: [line])

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())

    #expect(messages.count == 2)
    #expect(messages[0].sessionId == "aaaa" && messages[1].sessionId == "aaaa")
    let keys = Set(messages.map(\.dedupKey))
    #expect(keys.count == 2)
    #expect(messages.contains { $0.dedupKey.contains("researcher") })
}

@Test func testKimiCodeUnavailableWhenBaseMissing() {
    let provider = KimiCodeProvider(
        sessionsBaseURL: makeTempDir().appendingPathComponent("nope", isDirectory: true)
    )
    #expect(!provider.isAvailable)
    #expect(provider.enumerateFiles().isEmpty)
}

@Test func testKimiCodeParsesSessionTitles() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try makeKimiSession(
        at: dir, sessionId: "session_titled",
        stateJSON: #"{"id":"session_titled","cwd":"/repos/a","title":"Refactor the parser loop","updatedAt":1793454123897}"#,
        wireLines: []
    )
    try makeKimiSession(
        at: dir, sessionId: "session_untitled",
        stateJSON: #"{"id":"session_untitled","cwd":"/repos/a","updatedAt":1793454123897}"#,
        wireLines: []
    )

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    let metas = try await provider.parseSessionMeta(provider.enumerateSessionMetaFiles())

    #expect(metas.count == 1)
    let meta = metas[0]
    #expect(meta.sessionId == "titled")
    #expect(meta.agent == .kimiCode)
    #expect(meta.title == "Refactor the parser loop")
    #expect(meta.capturedAt == 1_793_454_123.897)
}

@Test func testKimiCodeSessionTitleFallsBackToMtime() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try makeKimiSession(
        at: dir, sessionId: "session_noUpdatedAt",
        stateJSON: #"{"id":"session_noUpdatedAt","cwd":"/repos/a","title":"old session"}"#,
        wireLines: []
    )

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    let files = provider.enumerateSessionMetaFiles()
    #expect(files.count == 1)
    let metas = try await provider.parseSessionMeta(files)
    #expect(metas.count == 1)
    #expect(metas[0].capturedAt == TimeInterval(files[0].mtime))
}

@Test func testKimiCodeSessionMetaIgnoresWireFiles() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try makeKimiSession(
        at: dir, sessionId: "session_aaaa",
        stateJSON: #"{"id":"session_aaaa","title":"t"}"#,
        wireLines: [usageLine(model: "kimi-code/k3", input: 10, output: 1, time: 1_780_651_200_000)]
    )

    let provider = KimiCodeProvider(sessionsBaseURL: dir)
    // Mirror the default parseFilesAndMeta call shape: wire paths + meta paths mixed.
    let mixed = provider.enumerateFiles() + provider.enumerateSessionMetaFiles()
    let metas = try await provider.parseSessionMeta(mixed)

    #expect(metas.count == 1)
    #expect(metas[0].title == "t")
}
