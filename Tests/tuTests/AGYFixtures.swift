import Foundation
import SQLite3
@testable import tu

struct AGYFixtureSummary {
    let conversationId: String
    var title = "TU AGY Support"
    var workspaceURIs = #"["file:///repos/agy-demo"]"#
    var lastModifiedTime = "2026-11-27 04:33:48.117438+00:00"
    var parentConversationId = ""
    var appDataDir = "antigravity-cli"
}

private func agyTestError() -> NSError {
    NSError(domain: "AGYFixtures", code: 1)
}

func executeAGYSQL(_ sql: String, at dbURL: URL) throws {
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else { throw agyTestError() }
    defer { sqlite3_close(db) }
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw agyTestError() }
}

@discardableResult
func makeAGYTranscript(
    at baseDir: URL,
    conversationId: String,
    lines: [String],
    fileName: String = "transcript.jsonl"
) throws -> URL {
    let logsDir = baseDir
        .appendingPathComponent("brain/\(conversationId)/.system_generated/logs", isDirectory: true)
    try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
    return try writeFile(logsDir, name: fileName, content: lines.joined(separator: "\n") + "\n")
}

func makeAGYStepLine(
    stepIndex: Int,
    source: String = "MODEL",
    type: String = "PLANNER_RESPONSE",
    status: String = "DONE",
    createdAt: String = "2026-11-27T04:33:39Z",
    model: String? = nil,
    inputTokens: Int? = nil,
    cacheReadTokens: Int? = nil,
    outputTokens: Int? = nil
) -> String {
    var obj: [String: Any] = [
        "step_index": stepIndex,
        "source": source,
        "type": type,
        "status": status,
        "created_at": createdAt
    ]
    if let model { obj["model"] = model }
    if let inputTokens { obj["input_tokens"] = inputTokens }
    if let cacheReadTokens { obj["cache_read_tokens"] = cacheReadTokens }
    if let outputTokens { obj["output_tokens"] = outputTokens }
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          let json = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return json
}

let agyDemoLines: [String] = [
    makeAGYStepLine(stepIndex: 0, source: "USER_EXPLICIT", type: "USER_INPUT", createdAt: "2026-11-27T04:33:38Z"),
    makeAGYStepLine(
        stepIndex: 1,
        createdAt: "2026-11-27T04:33:39Z",
        model: "gemini-4-neon-high",
        inputTokens: 18_459,
        cacheReadTokens: 0,
        outputTokens: 506
    ),
    makeAGYStepLine(stepIndex: 2, type: "GENERIC", createdAt: "2026-11-27T04:33:44Z"),
    makeAGYStepLine(
        stepIndex: 3,
        status: "RUNNING",
        createdAt: "2026-11-27T04:33:45Z",
        model: "gemini-4-neon-high",
        inputTokens: 100,
        cacheReadTokens: 0,
        outputTokens: 10
    ),
    makeAGYStepLine(
        stepIndex: 4,
        createdAt: "2026-11-27T04:33:46Z",
        model: "gemini-4-neon-high",
        inputTokens: 0,
        cacheReadTokens: 0,
        outputTokens: 0
    ),
    makeAGYStepLine(
        stepIndex: 5,
        source: "SYSTEM",
        type: "CHECKPOINT",
        createdAt: "2026-11-27T04:33:50Z",
        inputTokens: 9_706,
        cacheReadTokens: 512_348,
        outputTokens: 4_261
    )
]

@discardableResult
func makeAGYSummariesDB(
    at baseDir: URL,
    rows: [AGYFixtureSummary]
) throws -> URL {
    let dbURL = baseDir.appendingPathComponent("conversation_summaries.db")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else { throw agyTestError() }
    defer { sqlite3_close(db) }

    let schema = """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT '',
            workspace_uris TEXT NOT NULL DEFAULT '',
            last_modified_time DATETIME NOT NULL DEFAULT '',
            parent_conversation_id TEXT NOT NULL DEFAULT '',
            app_data_dir TEXT DEFAULT ''
        );
        """
    guard sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK else { throw agyTestError() }

    let insertSQL = """
        INSERT INTO conversation_summaries (
            conversation_id, title, workspace_uris, last_modified_time,
            parent_conversation_id, app_data_dir
        ) VALUES (?, ?, ?, ?, ?, ?)
        """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
        throw agyTestError()
    }
    defer { sqlite3_finalize(stmt) }

    for row in rows {
        sqlite3_bind_text(stmt, 1, row.conversationId, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 2, row.title, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 3, row.workspaceURIs, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 4, row.lastModifiedTime, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 5, row.parentConversationId, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 6, row.appDataDir, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw agyTestError() }
        sqlite3_reset(stmt)
    }
    return dbURL
}
