import Foundation
import SQLite3
import os

extension CacheStore {
    func exec(_ sql: String) {
        guard let db else { return }
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg {
                Self.logger.error("Exec failed: \(sql) — \(String(cString: errMsg))")
                sqlite3_free(errMsg)
            }
        }
    }

    func prepare(_ sql: String) -> OpaquePointer? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            Self.logger.error("Prepare failed: \(sql) — \(String(cString: sqlite3_errmsg(db)))")
            return nil
        }
        return stmt
    }

    func parseCSVColumn(_ stmt: OpaquePointer?, column: Int32) -> Set<String> {
        guard let text = sqlite3_column_text(stmt, column) else { return [] }
        let str = String(cString: text)
        guard !str.isEmpty else { return [] }
        return Set(str.components(separatedBy: ","))
    }

    func bindJSONSet(_ stmt: OpaquePointer?, index: Int32, set: Set<String>) {
        let data = (try? JSONEncoder().encode(set)) ?? Data("[]".utf8)
        _ = data.withUnsafeBytes { buf in
            sqlite3_bind_text(stmt, index, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(data.count), sqliteTransient)
        }
    }

    // Shared by projectUsage / modelUsage: binds optional agent + date range
    // to a prepared statement starting at index 1. Order matches the WHERE
    // fragment produced by `agentDateRangeFilter`.
    func bindAgentOptionalDateRange(
        _ stmt: OpaquePointer?,
        agent: Agent?,
        dateRange: (start: String, end: String)?
    ) {
        var bindIndex: Int32 = 1
        if let agent {
            sqlite3_bind_text(stmt, bindIndex, agent.rawValue, -1, sqliteTransient)
            bindIndex += 1
        }
        if let dateRange {
            sqlite3_bind_text(stmt, bindIndex, dateRange.start, -1, sqliteTransient)
            bindIndex += 1
            sqlite3_bind_text(stmt, bindIndex, dateRange.end, -1, sqliteTransient)
            bindIndex += 1
        }
    }

    // Returns the AND-joined filter fragment for optional agent/date filters,
    // or nil if neither applies. Caller appends to a SQL string that already
    // has a WHERE clause.
    func agentDateRangeFilter(
        agent: Agent?,
        dateRange: (start: String, end: String)?
    ) -> String? {
        guard agent != nil || dateRange != nil else { return nil }
        var parts: [String] = []
        if agent != nil { parts.append("agent = ?") }
        if dateRange != nil { parts.append("date >= ? AND date <= ?") }
        return " AND " + parts.joined(separator: " AND ")
    }
}
