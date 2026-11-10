import Foundation
import SQLite3

struct ZCodeProvider: AgentProvider {
    let agent: Agent = .zcode
    let supportsIncremental = true

    private let databaseURL: URL
    private let connection = SQLiteReadConnection()

    init(databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".zcode/cli/db/db.sqlite")) {
        self.databaseURL = databaseURL
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: databaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        guard isAvailable else { return [] }
        let walURL = URL(fileURLWithPath: databaseURL.path + "-wal")
        return [(path: databaseURL.path, mtime: max(databaseURL.fileMtime, walURL.fileMtime))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        guard files.contains(where: { $0.path == databaseURL.path }) else { return [] }
        return try parseSQLite(since: nil)
    }

    func parseIncremental(since: Int) throws -> [AssistantMessage] {
        try parseSQLite(since: since)
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        guard files.contains(where: { $0.path == databaseURL.path }), isAvailable else { return [] }
        let db = try openDatabase()
        guard try tableExists("session", db: db) else { return [] }
        return try readSessionTitles(db: db)
    }

    private func parseSQLite(since: Int?) throws -> [AssistantMessage] {
        guard isAvailable else { return [] }
        let db = try openDatabase()
        guard try tableExists("model_usage", db: db) else { return [] }

        let sessionDirs = try readSessionDirectories(db: db)
        var sql = """
            SELECT id, session_id, model_id, input_tokens, output_tokens,
                   cache_creation_input_tokens, cache_read_input_tokens, started_at
            FROM model_usage
            WHERE status IN ('completed', 'error', 'cancelled')
            """
        if since != nil {
            sql += " AND (completed_at >= ? OR completed_at IS NULL)"
        }
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        if let since {
            sqlite3_bind_int64(stmt, 1, Int64(since) * 1000)
        }

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic
        var messages: [AssistantMessage] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw queryError(db: db) }
            if let message = makeMessage(
                stmt: stmt, sessionDirs: sessionDirs, fmtFull: fmtFull, fmtBasic: fmtBasic
            ) {
                messages.append(message)
            }
        }
        return messages
    }

    private func makeMessage(
        stmt: OpaquePointer?,
        sessionDirs: [String: String],
        fmtFull: ISO8601DateFormatter,
        fmtBasic: ISO8601DateFormatter
    ) -> AssistantMessage? {
        guard let idPtr = sqlite3_column_text(stmt, 0),
              let sessionPtr = sqlite3_column_text(stmt, 1) else { return nil }
        let id = String(cString: idPtr)
        let sessionId = String(cString: sessionPtr)
        let model = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "unknown"

        let storedInput = Int(sqlite3_column_int64(stmt, 3))
        let output = Int(sqlite3_column_int64(stmt, 4))
        let cacheCreation = Int(sqlite3_column_int64(stmt, 5))
        let cacheRead = Int(sqlite3_column_int64(stmt, 6))
        // ZCode normalizes input to ordinary + cache write + cache read. Older
        // rows can leave input at zero while retaining only the cache breakdown.
        let inputSide = storedInput > 0 ? storedInput : cacheCreation + cacheRead
        guard inputSide > 0 || output > 0 else { return nil }

        let startedAt = sqlite3_column_int64(stmt, 7)
        guard startedAt > 0 else { return nil }
        guard let parsed = parseTimestamp(
            Int(startedAt), formatterFull: fmtFull, formatterBasic: fmtBasic
        ) else { return nil }

        return AssistantMessage(
            agent: .zcode,
            date: parsed.date,
            hour: parsed.hour,
            sessionId: sessionId,
            projectPath: sessionDirs[sessionId] ?? "",
            model: model,
            inputTokens: max(0, inputSide - cacheCreation - cacheRead),
            outputTokens: output,
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: id,
            filePath: databaseURL.path,
            timestamp: parsed.timestamp
        )
    }

    private func readSessionDirectories(db: OpaquePointer) throws -> [String: String] {
        let stmt = try prepare("SELECT id, directory FROM session", db: db)
        defer { sqlite3_finalize(stmt) }
        var directories: [String: String] = [:]
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return directories }
            guard step == SQLITE_ROW else { throw queryError(db: db) }
            if let id = sqlite3_column_text(stmt, 0), let directory = sqlite3_column_text(stmt, 1) {
                directories[String(cString: id)] = String(cString: directory)
            }
        }
    }

    private func readSessionTitles(db: OpaquePointer) throws -> [SessionMeta] {
        let stmt = try prepare("SELECT id, title, time_updated FROM session WHERE title != ''", db: db)
        defer { sqlite3_finalize(stmt) }
        var titles: [SessionMeta] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return titles }
            guard step == SQLITE_ROW else { throw queryError(db: db) }
            guard let id = sqlite3_column_text(stmt, 0), let title = sqlite3_column_text(stmt, 1) else { continue }
            let titleText = String(cString: title)
            guard !titleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            titles.append(SessionMeta(
                sessionId: String(cString: id),
                agent: .zcode,
                title: titleText,
                capturedAt: Double(sqlite3_column_int64(stmt, 2)) / 1000
            ))
        }
    }

    private func tableExists(_ table: String, db: OpaquePointer) throws -> Bool {
        let stmt = try prepare("SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?)", db: db)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, table, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw queryError(db: db) }
        return sqlite3_column_int(stmt, 0) == 1
    }

    private func openDatabase() throws -> OpaquePointer {
        guard let db = connection.open(path: databaseURL.path) else {
            throw ZCodeProviderError.openFailed(databaseURL.path)
        }
        return db
    }

    private func prepare(_ sql: String, db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw queryError(db: db)
        }
        return stmt!
    }

    private func queryError(db: OpaquePointer) -> ZCodeProviderError {
        .queryFailed(String(cString: sqlite3_errmsg(db)))
    }
}

private enum ZCodeProviderError: LocalizedError {
    case openFailed(String)
    case queryFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let path): "Could not open ZCode database at \(path)"
        case .queryFailed(let message): "Could not read ZCode database: \(message)"
        }
    }
}
