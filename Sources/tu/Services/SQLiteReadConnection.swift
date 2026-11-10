import Foundation
import SQLite3

// Long-lived read-only SQLite connection cached per provider instance.
// Connection is closed in deinit; in practice the holder lives as long as the
// app since WallViewModel's providers array is process-scoped.
final class SQLiteReadConnection: @unchecked Sendable {
    private var db: OpaquePointer?
    private var cachedPath: String?
    private var cachedInode: NSNumber?
    private let queue = DispatchQueue(label: "com.tu.sqlite-read-connection")

    func open(path: String) -> OpaquePointer? {
        queue.sync {
            // Reopen if the path or inode changed since the cached open. Providers
            // can rotate their databases on schema migrations / VACUUM INTO; without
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
