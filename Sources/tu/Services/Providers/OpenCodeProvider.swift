import Foundation
import SQLite3

struct OpenCodeProvider: AgentProvider {
    let agent: Agent = .openCode

    private let dataBaseURL: URL

    init(dataBaseURL: URL? = nil) {
        if let dataBaseURL {
            self.dataBaseURL = dataBaseURL
        } else if let xdg = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], !xdg.isEmpty {
            self.dataBaseURL = URL(fileURLWithPath: xdg).appendingPathComponent("opencode")
        } else if let env = ProcessInfo.processInfo.environment["OPENCODE_DATA_DIR"], !env.isEmpty {
            self.dataBaseURL = URL(fileURLWithPath: env)
        } else {
            self.dataBaseURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share/opencode")
        }
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: dataBaseURL.appendingPathComponent("opencode.db").path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        let dbURL = dataBaseURL.appendingPathComponent("opencode.db")
        let walURL = dataBaseURL.appendingPathComponent("opencode.db-wal")

        guard fm.fileExists(atPath: dbURL.path) else { return [] }
        let dbMtime = fileMtime(dbURL)
        let walMtime = fm.fileExists(atPath: walURL.path) ? fileMtime(walURL) : 0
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

    // MARK: - SQLite Parsing

    private struct ParsedMessage {
        let messageId: String
        let msg: AssistantMessage
    }

    private func parseSQLite(_ dbURL: URL, since: Int? = nil) -> [ParsedMessage] {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbURL.path, &db, flags, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }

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
        if let since {
            sql = "SELECT id, session_id, data FROM message WHERE updated_at > ?"
        } else {
            sql = "SELECT id, session_id, data FROM message"
        }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return messages }
        defer { sqlite3_finalize(stmt) }
        if let since {
            sqlite3_bind_int64(stmt, 1, Int64(since))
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
            let outputTokens = (tokens["output"] as? Int ?? 0) + (tokens["reasoning"] as? Int ?? 0)
            let cacheCreation = cache["write"] as? Int ?? 0
            let cacheRead = cache["read"] as? Int ?? 0
            let model = json["modelID"] as? String ?? "unknown"

            guard inputTokens > 0 || outputTokens > 0 else { continue }

            guard let dateHour = extractDateAndHour(from: time?["created"]) else { continue }

            messages.append(ParsedMessage(
                messageId: messageId,
                msg: AssistantMessage(
                    agent: .openCode,
                    date: dateHour.date,
                    hour: dateHour.hour,
                    sessionId: sessionId,
                    projectPath: sessionDirs[sessionId] ?? "",
                    model: model,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreation,
                    cacheReadTokens: cacheRead,
                    dedupKey: messageId,
                    filePath: dbURL.path
                )
            ))
        }

        return messages
    }

    // MARK: - Helpers

    private func extractDateAndHour(from value: Any?) -> (date: String, hour: Int)? {
        guard let value else { return nil }
        if let ts = value as? String {
            return parseTimestampAndHour(ts)
        } else if let ts = value as? Double {
            let interval = ts > 1_000_000_000_000 ? ts / 1000 : ts
            return dateAndHour(from: Date(timeIntervalSince1970: interval))
        } else if let ts = value as? Int {
            let interval = ts > 1_000_000_000 ? Double(ts) / 1000 : Double(ts)
            return dateAndHour(from: Date(timeIntervalSince1970: interval))
        }
        return nil
    }

    private func fileMtime(_ url: URL) -> Int {
        Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }

    private func parseTimestampAndHour(_ ts: String) -> (date: String, hour: Int) {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let dt = fmt.date(from: ts) {
            return dateAndHour(from: dt)
        }
        fmt.formatOptions = [.withInternetDateTime]
        if let dt = fmt.date(from: ts) {
            return dateAndHour(from: dt)
        }
        return ("", 0)
    }

    private func dateAndHour(from date: Date) -> (date: String, hour: Int) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day, .hour], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day, let h = comps.hour else {
            return ("", 0)
        }
        return (String(format: "%04d-%02d-%02d", y, m, d), h)
    }
}
