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

    // `alias` prefixes column names (e.g. "pm.") when the query joins tables
    // that share `agent` / `date` column names.
    func agentDateRangeFilter(
        agent: Agent?,
        dateRange: (start: String, end: String)?,
        alias: String = ""
    ) -> DateRangeFilter {
        guard agent != nil || dateRange != nil else { return .none }
        var parts: [String] = []
        var binds: [String] = []
        if let agent {
            parts.append("\(alias)agent = ?")
            binds.append(agent.rawValue)
        }
        if let dateRange {
            parts.append("\(alias)date >= ? AND \(alias)date <= ?")
            binds.append(dateRange.start)
            binds.append(dateRange.end)
        }
        return DateRangeFilter(fragment: " AND " + parts.joined(separator: " AND "), binds: binds)
    }
}

// SQL fragment + matching bind values for the optional agent/date filter.
// Returning both kills the positional-bind coupling that previously required
// a cross-file comment to keep `agentDateRangeFilter` and
// `bindAgentOptionalDateRange` in sync.
struct DateRangeFilter {
    let fragment: String
    let binds: [String]

    static let none = DateRangeFilter(fragment: "", binds: [])

    @discardableResult
    func bind(to stmt: OpaquePointer?, startingAt start: Int32 = 1) -> Int32 {
        for (i, value) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i) + start, value, -1, sqliteTransient)
        }
        return start + Int32(binds.count)
    }
}
