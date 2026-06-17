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
}
