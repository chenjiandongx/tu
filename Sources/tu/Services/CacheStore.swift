import Foundation
import SQLite3
import os

// SQLITE_TRANSIENT: tells SQLite to copy bound text. -1 reinterpretation because the C macro isn't imported.
let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class CacheStore: @unchecked Sendable {
    let db: OpaquePointer?
    let queue = DispatchQueue(label: "com.tu.cachestore")

    static let logger = Logger(subsystem: "com.tu.app", category: "CacheStore")

    // Single source of truth for the cache schema. Any change here flips
    // schemaVersion, which triggers a wipe + rebuild on the next launch
    // (see init). Semicolons separate statements for sqlite3_exec.
    // Each table includes agent in its PK so per-agent rows never collide
    // when multiple providers merge into the same aggregated table.
    //
    // Denormalization: daily_usage stores sessions/models/projects as JSON
    // blobs (rebuildable from parsed_messages) to keep heatmap reads single-row
    // instead of join queries. Cost is NOT denormalized — it's computed at read
    // time via a JOIN to parsed_messages so price refreshes don't require a
    // rebuild pass.
    // parsed_messages.normalized_model is the PricingEngine-normalized form
    // written at insert time so reads don't re-normalize per row.
    //
    // Indexes back specific read paths:
    //  - idx_parsed_messages_file        → deleteMessages by file_path on full-replace
    //  - idx_parsed_messages_hourly      → hourlyUsage + fetchUnionActiveHours
    //  - idx_parsed_messages_project     → projectUsage (date included for range scan)
    //  - idx_parsed_messages_norm_model  → modelUsage + availableModels
    //  - idx_cost_date_agent_model       → perAgentDayCost (covers GROUP BY exactly)
    private static let schemaSQL = """
CREATE TABLE IF NOT EXISTS daily_usage (
    date TEXT NOT NULL,
    agent TEXT NOT NULL,
    input_tokens INTEGER NOT NULL DEFAULT 0,
    output_tokens INTEGER NOT NULL DEFAULT 0,
    cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
    cache_read_tokens INTEGER NOT NULL DEFAULT 0,
    request_count INTEGER NOT NULL DEFAULT 0,
    session_count INTEGER NOT NULL DEFAULT 0,
    active_hours INTEGER NOT NULL DEFAULT 0,
    sessions_json TEXT NOT NULL DEFAULT '{}',
    models_json TEXT NOT NULL DEFAULT '[]',
    projects_json TEXT NOT NULL DEFAULT '[]',
    PRIMARY KEY (date, agent)
);
CREATE TABLE IF NOT EXISTS file_scan_log (
    path TEXT PRIMARY KEY,
    agent TEXT NOT NULL,
    mtime INTEGER NOT NULL,
    scanned_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS parsed_messages (
    dedup_key TEXT NOT NULL,
    agent TEXT NOT NULL,
    file_path TEXT NOT NULL,
    date TEXT NOT NULL,
    hour INTEGER NOT NULL DEFAULT 0,
    session_id TEXT NOT NULL DEFAULT '',
    project_path TEXT NOT NULL DEFAULT '',
    model TEXT NOT NULL DEFAULT '',
    input_tokens INTEGER NOT NULL DEFAULT 0,
    output_tokens INTEGER NOT NULL DEFAULT 0,
    cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
    cache_read_tokens INTEGER NOT NULL DEFAULT 0,
    timestamp REAL NOT NULL DEFAULT 0,
    normalized_model TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (dedup_key, agent)
);
CREATE INDEX IF NOT EXISTS idx_parsed_messages_file ON parsed_messages (file_path, agent);
CREATE INDEX IF NOT EXISTS idx_parsed_messages_hourly ON parsed_messages (date, agent, hour);
CREATE INDEX IF NOT EXISTS idx_parsed_messages_norm_model ON parsed_messages (agent, normalized_model);
CREATE INDEX IF NOT EXISTS idx_cost_date_agent_model ON parsed_messages (date, agent, normalized_model);
CREATE INDEX IF NOT EXISTS idx_parsed_messages_project ON parsed_messages (project_path, date);
CREATE TABLE IF NOT EXISTS session_meta (
    session_id TEXT NOT NULL,
    agent TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    captured_at REAL NOT NULL DEFAULT 0,
    PRIMARY KEY (session_id, agent)
);
CREATE INDEX IF NOT EXISTS idx_session_meta_agent ON session_meta (agent);
"""

    // FNV-1a 32-bit hash of schemaSQL. Deterministic (Foundation.Hasher is
    // per-process randomized, so unusable for a persisted value). Stored as
    // PRAGMA user_version; mismatch triggers a wipe. internal so @testable
    // tests can assert against it.
    internal static let schemaVersion: Int32 = {
        var hash: UInt32 = 2166136261
        for byte in CacheStore.schemaSQL.utf8 {
            hash ^= UInt32(byte)
            hash &*= 16777619
        }
        return Int32(bitPattern: hash)
    }()

    init(dbPath: String? = nil) {
        let path: String
        if let dbPath {
            path = dbPath
        } else {
            let dbDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/tu")
            try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
            path = dbDir.appendingPathComponent("cache.db").path
        }

        // ":memory:" is ephemeral; any other path (production nil included,
        // or test temp files) is file-backed and gets version-checked.
        let isFileBacked = path != ":memory:"
        // Must snapshot BEFORE open: SQLITE_OPEN_CREATE touches the file on open,
        // so without this flag first-ever install would close-delete-reopen needlessly.
        let fileExistedBefore = FileManager.default.fileExists(atPath: path)

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, var db else {
            Self.logger.fault("Failed to open database at \(path)")
            self.db = nil
            return
        }

        var currentVersion: Int32 = 0
        var versionStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &versionStmt, nil) == SQLITE_OK {
            if sqlite3_step(versionStmt) == SQLITE_ROW {
                currentVersion = sqlite3_column_int(versionStmt, 0)
            }
            sqlite3_finalize(versionStmt)
        }

        if isFileBacked && fileExistedBefore && currentVersion != Self.schemaVersion {
            sqlite3_close(db)
            // Remove all three files: WAL mode creates cache.db-wal and
            // cache.db-shm alongside cache.db. Deleting only cache.db leaves
            // stale WAL/SHM that the next open would try to replay against the
            // empty new DB, corrupting it.
            try? FileManager.default.removeItem(atPath: path)
            try? FileManager.default.removeItem(atPath: "\(path)-wal")
            try? FileManager.default.removeItem(atPath: "\(path)-shm")
            var newDB: OpaquePointer?
            guard sqlite3_open_v2(path, &newDB, flags, nil) == SQLITE_OK, let newDB else {
                Self.logger.fault("Failed to reopen database at \(path)")
                self.db = nil
                return
            }
            db = newDB
        }

        self.db = db
        // 5s busy timeout only for the on-disk production DB; in-memory test DBs are single-connection and the timeout would mask test deadlocks.
        if dbPath == nil { sqlite3_busy_timeout(db, 5000) }
        // Schema + user_version go through the default rollback journal first
        // so page 1 (header) lands in cache.db on disk. If WAL were enabled
        // before these writes, the header would live only in cache.db-wal and
        // external readers opening cache.db directly would see user_version=0.
        createSchema()
        exec("PRAGMA user_version = \(Self.schemaVersion)")
        // WAL + synchronous=NORMAL is the SQLite-recommended fast/safe combo
        // for cache-style databases whose contents are fully rebuildable from
        // source (CLAUDE.md: "Cache DB is fully rebuildable from source
        // files"). WAL is persistent across opens (DB header) but harmless to
        // set every connection; synchronous=NORMAL skips the per-commit fsync
        // barrier. temp_store=MEMORY keeps GROUP BY temp B-trees in RAM, which
        // speeds up rebuildAggregates and the cost/model read queries.
        // journal_mode=WAL returns a row (the new mode) — exec uses
        // sqlite3_exec which applies the side effect regardless.
        exec("PRAGMA journal_mode=WAL")
        exec("PRAGMA synchronous=NORMAL")
        exec("PRAGMA temp_store=MEMORY")
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    // MARK: - Schema

    private func createSchema() {
        exec(Self.schemaSQL)
    }
}
