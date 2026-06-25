import Foundation
import SQLite3

// JSONSerialization + [String: Any] parsing is deliberate, not a smell.
// Codable was benchmarked and rejected — per-key decode overhead doesn't
// fit the budget for these high-volume JSONL parsers. Do not refactor.

struct OpenCodeProvider: AgentProvider {
    let agent: Agent = .openCode
    let supportsIncremental = true

    private let dataBaseURL: URL
    // Long-lived read-only connection shared across parseSQLite / readSessionTitles.
    // At the 15s poll cadence this avoids ~240 open/close cycles per hour.
    private let connection = SQLiteReadConnection()

    init(dataBaseURL: URL? = nil) {
        self.dataBaseURL = dataBaseURL ?? Self.dataBaseURL(
            environment: ProcessInfo.processInfo.environment,
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser
        )
    }

    static func dataBaseURL(environment: [String: String], homeDirectory: URL) -> URL {
        if let xdg = environment["XDG_DATA_HOME"], !xdg.isEmpty {
            return URL(fileURLWithPath: xdg).appendingPathComponent("opencode")
        }
        if let env = environment["OPENCODE_DATA_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        return homeDirectory.appendingPathComponent(".local/share/opencode")
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: dataBaseURL.appendingPathComponent("opencode.db").path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        let dbURL = dataBaseURL.appendingPathComponent("opencode.db")
        let walURL = dataBaseURL.appendingPathComponent("opencode.db-wal")

        guard fm.fileExists(atPath: dbURL.path) else { return [] }
        let dbMtime = dbURL.fileMtime
        let walMtime = fm.fileExists(atPath: walURL.path) ? walURL.fileMtime : 0
        return [(path: dbURL.path, mtime: max(dbMtime, walMtime))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var results: [AssistantMessage] = []

        for file in files {
            let url = URL(fileURLWithPath: file.path)
            if url.pathExtension == "db" {
                for parsed in parseSQLite(url) {
                    results.append(parsed.msg)
                }
            }
        }

        return results
    }

    func parseIncremental(since: Int) throws -> [AssistantMessage] {
        let dbURL = dataBaseURL.appendingPathComponent("opencode.db")
        return parseSQLite(dbURL, since: since).map(\.msg)
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        let dbURL = dataBaseURL.appendingPathComponent("opencode.db")
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        return readSessionTitles(dbURL)
    }

    private func readSessionTitles(_ dbURL: URL) -> [SessionMeta] {
        guard let db = connection.open(path: dbURL.path) else { return [] }

        let sql = "SELECT id, title, time_updated FROM session WHERE title != ''"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var results: [SessionMeta] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idPtr = sqlite3_column_text(stmt, 0),
                  let titlePtr = sqlite3_column_text(stmt, 1) else { continue }
            let id = String(cString: idPtr)
            let title = String(cString: titlePtr)
            let capturedAt = TimeInterval(sqlite3_column_int64(stmt, 2))
            results.append(SessionMeta(sessionId: id, agent: .openCode, title: title, capturedAt: capturedAt))
        }
        return results
    }

    // MARK: - SQLite Parsing

    private struct ParsedMessage {
        let messageId: String
        let msg: AssistantMessage
    }

    private func parseSQLite(_ dbURL: URL, since: Int? = nil) -> [ParsedMessage] {
        guard let db = connection.open(path: dbURL.path) else { return [] }

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var sessionDirs = [String: String]()
        var dirStmt: OpaquePointer?
        let dirSQL = "SELECT id, directory FROM session"
        if sqlite3_prepare_v2(db, dirSQL, -1, &dirStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(dirStmt) }
            while sqlite3_step(dirStmt) == SQLITE_ROW {
                if let id = sqlite3_column_text(dirStmt, 0), let dir = sqlite3_column_text(dirStmt, 1) {
                    sessionDirs[String(cString: id)] = String(cString: dir)
                }
            }
        }

        var messages: [ParsedMessage] = []
        var stmt: OpaquePointer?
        let sql: String
        if since != nil {
            sql = "SELECT id, session_id, data FROM message WHERE time_updated > ?"
        } else {
            sql = "SELECT id, session_id, data FROM message"
        }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return messages }
        defer { sqlite3_finalize(stmt) }
        if let since {
            // `since` is seconds (from file_scan_log.scanned_at, set via Date.now.timeIntervalSince1970);
            // message.time_updated is milliseconds. Convert before binding or the WHERE
            // matches every row (ms numerically > seconds), making the incremental path
            // a silent full scan on every refresh.
            sqlite3_bind_int64(stmt, 1, Int64(since) * 1000)
        }

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = sqlite3_column_text(stmt, 0),
                  let dataStr = sqlite3_column_text(stmt, 2) else { continue }
            let messageId = String(cString: idStr)
            let sessionId = String(cString: sqlite3_column_text(stmt, 1))
            let data = Data(String(cString: dataStr).utf8)

            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["role"] as? String == "assistant" else { continue }

            let time = json["time"] as? [String: Any]
            guard time?["completed"] != nil else { continue }

            let tokens = json["tokens"] as? [String: Any] ?? [:]
            let cache = tokens["cache"] as? [String: Any] ?? [:]
            let inputTokens = tokens["input"] as? Int ?? 0
            // Mirrors Codex: reasoning is billed as output.
            let outputTokens = (tokens["output"] as? Int ?? 0) + (tokens["reasoning"] as? Int ?? 0)
            let cacheCreation = cache["write"] as? Int ?? 0
            let cacheRead = cache["read"] as? Int ?? 0
            let model = json["modelID"] as? String ?? "unknown"

            guard inputTokens > 0 || outputTokens > 0 else { continue }

            guard let parsed = parseTimestamp(time?["created"], formatterFull: fmtFull, formatterBasic: fmtBasic) else { continue }

            messages.append(ParsedMessage(
                messageId: messageId,
                msg: AssistantMessage(
                    agent: .openCode,
                    date: parsed.date,
                    hour: parsed.hour,
                    sessionId: sessionId,
                    projectPath: sessionDirs[sessionId] ?? "",
                    model: model,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreation,
                    cacheReadTokens: cacheRead,
                    dedupKey: messageId,
                    filePath: dbURL.path,
                    timestamp: parsed.timestamp
                )
            ))
        }

        return messages
    }
}

// Long-lived read-only SQLite connection cached per OpenCodeProvider instance.
// Connection is closed in deinit; in practice the holder lives as long as the
// app since WallViewModel's providers array is process-scoped.
private final class SQLiteReadConnection: @unchecked Sendable {
    private var db: OpaquePointer?
    private var cachedPath: String?
    private var cachedInode: NSNumber?
    private let queue = DispatchQueue(label: "com.tu.opencode-connection")

    func open(path: String) -> OpaquePointer? {
        queue.sync {
            // Reopen if the path or inode changed since the cached open. OpenCode
            // rotates opencode.db on schema migrations / VACUUM INTO; without
            // this check the cached handle would stick to the unlinked inode and
            // reads would silently return stale data.
            let currentInode = (try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? NSNumber
            if let db, cachedPath == path, let currentInode, currentInode == cachedInode {
                return db
            }
            if let db {
                sqlite3_close(db)
                self.db = nil
            }
            var newDB: OpaquePointer?
            let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
            guard sqlite3_open_v2(path, &newDB, flags, nil) == SQLITE_OK else { return nil }
            self.db = newDB
            self.cachedPath = path
            self.cachedInode = currentInode
            return newDB
        }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }
}
