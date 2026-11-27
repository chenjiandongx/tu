import Foundation
import Testing
@testable import tu

@Test func testAGYParsesPlannerAndCheckpointWithModelInheritance() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let convId = "11111111-2222-4333-8444-555555555555"
    _ = try makeAGYTranscript(at: dir, conversationId: convId, lines: agyDemoLines)
    // Sibling full transcript must be ignored so steps aren't double-scanned.
    _ = try makeAGYTranscript(at: dir, conversationId: convId, lines: agyDemoLines, fileName: "transcript_full.jsonl")
    try makeAGYSummariesDB(at: dir, rows: [
        AGYFixtureSummary(
            conversationId: convId,
            title: "Build AGY Parser",
            workspaceURIs: #"["file:///repos/my%20app"]"#,
            lastModifiedTime: "2026-11-27 04:33:50.117438+00:00"
        ),
        // Desktop antigravity row should be excluded from CLI session titles.
        AGYFixtureSummary(
            conversationId: "desktop-only-id",
            title: "Desktop Session",
            appDataDir: "antigravity"
        )
    ])

    let provider = AGYProvider(baseURL: dir)
    #expect(provider.isAvailable)

    let files = provider.enumerateFiles()
    #expect(files.count == 1)
    #expect(files.first?.path.hasSuffix("\(convId)/.system_generated/logs/transcript.jsonl") == true)

    let metaFiles = provider.enumerateSessionMetaFiles()
    #expect(metaFiles.count == 1)

    let (messages, metas) = try await provider.parseFilesAndMeta(
        messageFiles: files,
        metadataFiles: metaFiles
    )

    #expect(messages.count == 2)
    let first = try #require(messages.first)
    #expect(first.agent == .agy)
    #expect(first.sessionId == convId)
    #expect(first.projectPath == "/repos/my app")
    #expect(first.model == "gemini-4-neon-high")
    #expect(first.inputTokens == 18_459)
    #expect(first.outputTokens == 506)
    #expect(first.cacheReadTokens == 0)
    #expect(first.cacheCreationTokens == 0)
    #expect(first.dedupKey == "\(convId)|1")
    #expect(first.filePath == files.first?.path)

    let checkpoint = try #require(messages.last)
    #expect(checkpoint.model == "gemini-4-neon-high")
    #expect(checkpoint.inputTokens == 9_706)
    #expect(checkpoint.cacheReadTokens == 512_348)
    #expect(checkpoint.outputTokens == 4_261)
    #expect(checkpoint.dedupKey == "\(convId)|5")

    #expect(metas.count == 1)
    let meta = try #require(metas.first)
    #expect(meta.sessionId == convId)
    #expect(meta.agent == .agy)
    #expect(meta.title == "Build AGY Parser")
    let expectedCaptured = TimestampFormatters.full.date(from: "2026-11-27T04:33:50.117438+00:00")!.timeIntervalSince1970
    #expect(abs(meta.capturedAt - expectedCaptured) < 0.001)
}

@Test func testAGYCheckpointWithoutPriorModelFallsBackToUnknown() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let convId = "conv-ckpt-first"
    try makeAGYTranscript(at: dir, conversationId: convId, lines: [
        makeAGYStepLine(
            stepIndex: 0,
            source: "SYSTEM",
            type: "CHECKPOINT",
            createdAt: "2026-11-27T04:33:50Z",
            inputTokens: 100,
            cacheReadTokens: 200,
            outputTokens: 50
        )
    ])

    let provider = AGYProvider(baseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.count == 1)
    #expect(messages.first?.model == "unknown")
    #expect(messages.first?.projectPath == "")
}

@Test func testAGYSubagentInheritsParentWorkspace() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let parentId = "parent-conv"
    let childId = "child-conv"
    try makeAGYTranscript(at: dir, conversationId: childId, lines: [
        makeAGYStepLine(
            stepIndex: 1,
            createdAt: "2026-11-27T04:34:00Z",
            model: "gemini-3-flash-preview",
            inputTokens: 500,
            cacheReadTokens: 100,
            outputTokens: 80
        )
    ])
    try makeAGYSummariesDB(at: dir, rows: [
        AGYFixtureSummary(
            conversationId: parentId,
            title: "Parent",
            workspaceURIs: #"["file:///repos/parent-proj"]"#
        ),
        AGYFixtureSummary(
            conversationId: childId,
            title: "Child",
            workspaceURIs: "",
            parentConversationId: parentId
        )
    ])

    let provider = AGYProvider(baseURL: dir)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.count == 1)
    #expect(messages.first?.projectPath == "/repos/parent-proj")
}

@Test func testAGYSQLiteTimestampAndWALInvalidation() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("brain"), withIntermediateDirectories: true)

    let dbURL = try makeAGYSummariesDB(at: dir, rows: [])
    try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(-3_600)],
        ofItemAtPath: dbURL.path
    )
    let provider = AGYProvider(baseURL: dir)
    let before = try #require(provider.enumerateSessionMetaFiles().first?.mtime)

    _ = try writeFile(dir, name: "conversation_summaries.db-wal", content: "wal-update")
    let after = try #require(provider.enumerateSessionMetaFiles().first?.mtime)
    #expect(after > before)

    let fmtFull = TimestampFormatters.full
    let fmtBasic = TimestampFormatters.basic
    #expect(AGYProvider.parseSQLiteTimestamp("2026-11-26 15:01:32.03088+00:00", fmtFull: fmtFull, fmtBasic: fmtBasic) != nil)
    #expect(AGYProvider.parseSQLiteTimestamp("2026-11-27 04:33:48+00:00", fmtFull: fmtFull, fmtBasic: fmtBasic) != nil)
}

@Test func testAGYUnavailableAndIgnoresNonConversationDirs() {
    let missing = AGYProvider(baseURL: makeTempDir().appendingPathComponent("nope"))
    #expect(!missing.isAvailable)
    #expect(missing.enumerateFiles().isEmpty)
    #expect(missing.enumerateSessionMetaFiles().isEmpty)

    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let mediaDir = dir.appendingPathComponent("brain/tempmediaStorage", isDirectory: true)
    try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
    let provider = AGYProvider(baseURL: dir)
    #expect(provider.isAvailable)
    #expect(provider.enumerateFiles().isEmpty)
}

@Test func testAGYIncompatibleSummarySchemaThrows() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try makeAGYTranscript(at: dir, conversationId: "conv-1", lines: agyDemoLines)

    // Create a broken table missing columns so SQLite prepare fails instead of silently swallowing.
    let dbURL = dir.appendingPathComponent("conversation_summaries.db")
    try executeAGYSQL("CREATE TABLE conversation_summaries (conversation_id TEXT)", at: dbURL)

    let provider = AGYProvider(baseURL: dir)
    do {
        _ = try await provider.parseFiles(provider.enumerateFiles())
        Issue.record("Expected AGYProvider to throw on incompatible schema")
    } catch {
        #expect(error.localizedDescription.contains("AGY"))
    }
}

@Test func testAGYClampsNegativeTokensAndToleratesNullAppDataDir() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let convId = "conv-edge"
    try makeAGYTranscript(at: dir, conversationId: convId, lines: [
        makeAGYStepLine(
            stepIndex: 1,
            createdAt: "2026-11-27T04:34:00Z",
            model: "gemini-3-flash-preview",
            inputTokens: -50,
            cacheReadTokens: 0,
            outputTokens: 42
        )
    ])
    let dbURL = try makeAGYSummariesDB(at: dir, rows: [])
    try executeAGYSQL("""
        INSERT INTO conversation_summaries (conversation_id, title, workspace_uris, last_modified_time, app_data_dir)
        VALUES ('conv-edge', 'Legacy Row', '', '2026-11-27 04:34:00+00:00', NULL)
        """, at: dbURL)

    let provider = AGYProvider(baseURL: dir)
    let (messages, metas) = try await provider.parseFilesAndMeta(
        messageFiles: provider.enumerateFiles(),
        metadataFiles: provider.enumerateSessionMetaFiles()
    )
    #expect(messages.count == 1)
    #expect(messages.first?.inputTokens == 0)
    #expect(messages.first?.outputTokens == 42)
    #expect(metas.count == 1)
    #expect(metas.first?.title == "Legacy Row")
}

@Test(arguments: [false, true])
func testAGYDesktopParsingAndSourceIsolation(includeCLI: Bool) async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("antigravity-cli")
    let desktop = dir.appendingPathComponent("antigravity")
    try makeAGYTranscript(at: desktop, conversationId: "desktop-child", lines: agyDemoLines)
    try makeAGYTranscript(at: desktop, conversationId: "desktop-child", lines: agyDemoLines, fileName: "transcript_full.jsonl")
    try makeAGYSummariesDB(at: desktop, rows: [
        AGYFixtureSummary(conversationId: "desktop-parent", workspaceURIs: #"["file:///repos/desktop"]"#, appDataDir: "antigravity"),
        AGYFixtureSummary(
            conversationId: "desktop-child", title: "Desktop", workspaceURIs: "",
            parentConversationId: "desktop-parent", appDataDir: "antigravity"
        ),
        AGYFixtureSummary(conversationId: "cli-session", title: "Wrong source", appDataDir: "antigravity-cli")
    ])
    if includeCLI {
        try makeAGYTranscript(at: cli, conversationId: "cli-session", lines: agyDemoLines)
        try makeAGYSummariesDB(at: cli, rows: [
            AGYFixtureSummary(conversationId: "cli-session", title: "CLI", workspaceURIs: #"["file:///repos/cli"]"#),
            AGYFixtureSummary(conversationId: "desktop-child", title: "Wrong source", appDataDir: "antigravity")
        ])
    }
    let provider = AGYProvider(baseURL: cli, desktopBaseURL: desktop)
    #expect(provider.isAvailable)
    #expect(provider.enumerateFiles().count == (includeCLI ? 2 : 1))
    #expect(provider.enumerateSessionMetaFiles().count == (includeCLI ? 2 : 1))
    let result = try await provider.parseFilesAndMeta(
        messageFiles: provider.enumerateFiles(), metadataFiles: provider.enumerateSessionMetaFiles()
    )
    let desktopMessages = result.messages.filter { $0.sessionId == "desktop-child" }
    #expect(desktopMessages.count == 2)
    #expect(desktopMessages.allSatisfy { $0.projectPath == "/repos/desktop" })
    #expect(desktopMessages.last?.model == "gemini-4-neon-high")
    #expect(result.meta.first { $0.sessionId == "desktop-child" }?.title == "Desktop")
    #expect(!result.meta.contains { $0.title == "Wrong source" })
    if includeCLI {
        #expect(result.messages.filter { $0.sessionId == "cli-session" }.allSatisfy { $0.projectPath == "/repos/cli" })
        #expect(result.meta.first { $0.sessionId == "cli-session" }?.title == "CLI")
    }
    let desktopMeta = try await provider.parseSessionMeta(provider.enumerateSessionMetaFiles().filter { $0.path.hasPrefix(desktop.path + "/") })
    #expect(desktopMeta.count == 2)
    #expect(!desktopMeta.contains { $0.sessionId == "cli-session" })
}

@Test func testAGYBothMissingAndDesktopWithoutIndex() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let desktop = dir.appendingPathComponent("desktop")
    let provider = AGYProvider(baseURL: dir.appendingPathComponent("cli"), desktopBaseURL: desktop)
    #expect(!provider.isAvailable)
    #expect(provider.enumerateFiles().isEmpty)
    try makeAGYTranscript(at: desktop, conversationId: "no-index", lines: agyDemoLines)
    #expect(provider.isAvailable)
    let messages = try await provider.parseFiles(provider.enumerateFiles())
    #expect(messages.count == 2)
    #expect(messages.allSatisfy { $0.projectPath.isEmpty })
    #expect(provider.enumerateSessionMetaFiles().isEmpty)
}

@Test func testAGYMetadataWALInvalidationIsSourceSpecific() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("cli")
    let desktop = dir.appendingPathComponent("desktop")
    for root in [cli, desktop] {
        try makeAGYTranscript(at: root, conversationId: "fixture", lines: [])
        let db = try makeAGYSummariesDB(at: root, rows: [])
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-3_600)], ofItemAtPath: db.path)
    }
    let provider = AGYProvider(baseURL: cli, desktopBaseURL: desktop)
    let before = provider.enumerateSessionMetaFiles()
    try writeFile(desktop, name: "conversation_summaries.db-wal", content: "wal-update")
    let after = provider.enumerateSessionMetaFiles()
    #expect(after[0].mtime == before[0].mtime)
    #expect(after[1].mtime > before[1].mtime)
}
