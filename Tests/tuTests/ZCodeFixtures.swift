import Foundation
import SQLite3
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
    NSError(domain: "ZCodeFixtures", code: 1)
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
