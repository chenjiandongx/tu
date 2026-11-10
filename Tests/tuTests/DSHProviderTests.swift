import Foundation
import Testing
@testable import tu

@Test func testDSHParsesUsageAndMetaInSinglePass() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try makeDSHSession(at: dir, sessionDir: "session-11111111-2222-4333-8444-555555555555", lines: dshDemoLines)

    let provider = DSHProvider(sessionsBaseURL: dir)
    #expect(provider.isAvailable)
    let files = provider.enumerateFiles()
    #expect(files.count == 1)

    let (messages, metas) = try await provider.parseFilesAndMeta(messageFiles: files, metadataFiles: [])

    // The zero-usage row is dropped.
    #expect(messages.count == 2)
    let m = try #require(messages.first)
    #expect(m.agent == .dsh)
    #expect(m.model == "deepseek-flash")
    #expect(m.inputTokens == 11_939)
    #expect(m.outputTokens == 64)
    #expect(m.cacheReadTokens == 0)
    #expect(m.cacheCreationTokens == 0)
    #expect(m.sessionId == "11111111-2222-4333-8444-555555555555")
    #expect(m.projectPath == "/repos/dsh-demo")
    // JSONSerialization bridges epoch-ms integers to NSNumber, whose Double
    // coercion renders "1794300316517.0" in stringifyTimestamp — same as Kimi.
    #expect(m.dedupKey == "11111111-2222-4333-8444-555555555555|1794300316517.0|deepseek-flash|11939|64|0|0")
    #expect(m.filePath == files.first?.path)

    // dateAndHour uses Calendar.current, so date/hour are timezone-dependent;
    // derive expectations the same way.
    let expected = dateAndHour(from: Date(timeIntervalSince1970: 1_794_300_316.517))
    #expect(m.date == expected.date)
    #expect(m.hour == expected.hour)
    #expect(m.timestamp == 1_794_300_316.517)

    // Last session/title row wins over the earlier fallback.
    #expect(metas.count == 1)
    let meta = try #require(metas.first)
    #expect(meta.sessionId == "11111111-2222-4333-8444-555555555555")
    #expect(meta.agent == .dsh)
    #expect(meta.title == "Final title")
    #expect(meta.capturedAt == 1_794_300_316.256)
}

@Test func testDSHParsesZstdSessionEndToEnd() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let sessionDir = dir.appendingPathComponent("--repos-dsh-demo--/session-11111111-2222-4333-8444-555555555555", isDirectory: true)
    try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
    try Data(dshCompressedSession).write(to: sessionDir.appendingPathComponent("session.v4.jsonl.zstd"))

    let provider = DSHProvider(sessionsBaseURL: dir)
    let (messages, metas) = try await provider.parseFilesAndMeta(messageFiles: provider.enumerateFiles(), metadataFiles: [])

    // Same event stream as the plain fixture: 2 messages, latest title.
    #expect(messages.count == 2)
    #expect(messages.allSatisfy { $0.model == "deepseek-flash" && $0.projectPath == "/repos/dsh-demo" })
    #expect(Set(messages.map(\.dedupKey)).count == 2)
    #expect(metas.first?.title == "Final title")
}

@Test func testDSHOnlyConsumesV4Files() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let sessionDir = dir.appendingPathComponent("--repos-dsh-demo--/session-99999999-2222-4333-8444-555555555555", isDirectory: true)
    try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
    for name in ["session.v3.jsonl.zstd", "session.v2.jsonl", "session.v5.jsonl.zstd", "session.lock", "notes.txt"] {
        _ = try writeFile(sessionDir, name: name, content: "{}")
    }

    let provider = DSHProvider(sessionsBaseURL: dir)
    #expect(provider.enumerateFiles().isEmpty)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.isEmpty)
}

@Test func testDSHPrefersZstdWhenBothVariantsExist() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try makeDSHSession(at: dir, sessionDir: "session-11111111-2222-4333-8444-555555555555", lines: dshDemoLines)
    let sessionDir = dir.appendingPathComponent("--repos-dsh-demo--/session-11111111-2222-4333-8444-555555555555", isDirectory: true)
    try Data(dshCompressedSession).write(to: sessionDir.appendingPathComponent("session.v4.jsonl.zstd"))

    let files = DSHProvider(sessionsBaseURL: dir).enumerateFiles()
    #expect(files.count == 1)
    #expect(files.first?.path.hasSuffix("session.v4.jsonl.zstd") == true)
}

@Test func testDSHUnavailableWhenBaseMissing() {
    let provider = DSHProvider(sessionsBaseURL: makeTempDir().appendingPathComponent("nope"))
    #expect(!provider.isAvailable)
    #expect(provider.enumerateFiles().isEmpty)
}
