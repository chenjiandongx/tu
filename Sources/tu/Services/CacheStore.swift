import Foundation
import SQLite3

final class CacheStore: @unchecked Sendable {
    private let db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.tu.cachestore")
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() {
        let dbDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/tu")
        try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let dbPath = dbDir.appendingPathComponent("cache.db").path

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbPath, &db, flags, nil) == SQLITE_OK, let db else {
            self.db = nil
            return
        }
        self.db = db
        sqlite3_busy_timeout(db, 5000)
        createSchema()
        migrateSchema()
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    // MARK: - Schema

    private func createSchema() {
        exec("""
        CREATE TABLE IF NOT EXISTS daily_usage (
            date TEXT NOT NULL,
            agent TEXT NOT NULL,
            input_tokens INTEGER NOT NULL DEFAULT 0,
            output_tokens INTEGER NOT NULL DEFAULT 0,
            cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
            cache_read_tokens INTEGER NOT NULL DEFAULT 0,
            session_count INTEGER NOT NULL DEFAULT 0,
            sessions_json TEXT NOT NULL DEFAULT '{}',
            models_json TEXT NOT NULL DEFAULT '[]',
            projects_json TEXT NOT NULL DEFAULT '[]',
            PRIMARY KEY (date, agent)
        )
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS file_scan_log (
            path TEXT PRIMARY KEY,
            agent TEXT NOT NULL,
            mtime INTEGER NOT NULL,
            scanned_at INTEGER NOT NULL
        )
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS project_usage (
            project_path TEXT NOT NULL,
            agent TEXT NOT NULL,
            input_tokens INTEGER NOT NULL DEFAULT 0,
            output_tokens INTEGER NOT NULL DEFAULT 0,
            cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
            cache_read_tokens INTEGER NOT NULL DEFAULT 0,
            session_count INTEGER NOT NULL DEFAULT 0,
            sessions_json TEXT NOT NULL DEFAULT '{}',
            PRIMARY KEY (project_path, agent)
        )
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS parsed_messages (
            dedup_key TEXT NOT NULL,
            agent TEXT NOT NULL,
            file_path TEXT NOT NULL,
            date TEXT NOT NULL,
            session_id TEXT NOT NULL DEFAULT '',
            project_path TEXT NOT NULL DEFAULT '',
            model TEXT NOT NULL DEFAULT '',
            input_tokens INTEGER NOT NULL DEFAULT 0,
            output_tokens INTEGER NOT NULL DEFAULT 0,
            cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
            cache_read_tokens INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (dedup_key, agent)
        )
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_file ON parsed_messages (file_path, agent)")
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_date ON parsed_messages (date, agent)")
        exec("""
        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
        """)
    }

    private func migrateSchema() {
        let version = getMeta("schema_version")
        if version == nil {
            // Check if this is a v1 DB that needs migration
            if hasColumn("daily_usage", column: "agent") == false {
                migrateV1ToV2()
            } else if hasColumn("file_scan_log", column: "agent") == false {
                // daily_usage already has v2 schema but file_scan_log doesn't
                exec("DROP TABLE IF EXISTS file_scan_log")
                exec("""
                CREATE TABLE IF NOT EXISTS file_scan_log (
                    path TEXT PRIMARY KEY,
                    agent TEXT NOT NULL,
                    mtime INTEGER NOT NULL,
                    scanned_at INTEGER NOT NULL
                )
                """)
            }
            setMeta("schema_version", "5")
        } else if version == "4" {
            migrateV4ToV5()
        } else if version != "5" {
            exec("DELETE FROM daily_usage")
            exec("DELETE FROM project_usage")
            exec("DELETE FROM file_scan_log")
            exec("DELETE FROM parsed_messages")
            setMeta("schema_version", "5")
        }
    }

    private func migrateV1ToV2() {
        // Rename old daily_usage table
        exec("ALTER TABLE daily_usage RENAME TO daily_usage_v1_backup")
        // Drop old file_scan_log so it gets recreated with agent column
        exec("DROP TABLE IF EXISTS file_scan_log")
        // Create new v2 schema
        createSchema()
        // Copy Claude Code data with agent = 'claude_code'
        exec("""
        INSERT INTO daily_usage (
            date, agent, input_tokens, output_tokens, cache_creation_tokens,
            cache_read_tokens, session_count, sessions_json, models_json, projects_json
        )
        SELECT
            date, 'claude_code', input_tokens, output_tokens, cache_creation_tokens,
            cache_read_tokens, session_count, sessions_json, models_json, projects_json
        FROM daily_usage_v1_backup
        """)
        exec("DROP TABLE daily_usage_v1_backup")
    }

    private func migrateV4ToV5() {
        exec("""
        CREATE TABLE IF NOT EXISTS parsed_messages (
            dedup_key TEXT NOT NULL,
            agent TEXT NOT NULL,
            file_path TEXT NOT NULL,
            date TEXT NOT NULL,
            session_id TEXT NOT NULL DEFAULT '',
            project_path TEXT NOT NULL DEFAULT '',
            model TEXT NOT NULL DEFAULT '',
            input_tokens INTEGER NOT NULL DEFAULT 0,
            output_tokens INTEGER NOT NULL DEFAULT 0,
            cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
            cache_read_tokens INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (dedup_key, agent)
        )
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_file ON parsed_messages (file_path, agent)")
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_date ON parsed_messages (date, agent)")
        exec("DELETE FROM file_scan_log")
        setMeta("schema_version", "5")
    }

    private func hasTable(_ name: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type='table' AND name=?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, name, -1, transient)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private func hasColumn(_ table: String, column: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        let sql = "PRAGMA table_info(\(table))"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let colName = String(cString: sqlite3_column_text(stmt, 1))
            if colName == column { return true }
        }
        return false
    }

    // MARK: - Meta

    private func getMeta(_ key: String) -> String? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        let sql = "SELECT value FROM meta WHERE key = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return String(cString: sqlite3_column_text(stmt, 0))
    }

    private func setMeta(_ key: String, _ value: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        let sql = "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, transient)
        sqlite3_bind_text(stmt, 2, value, -1, transient)
        sqlite3_step(stmt)
    }

    // MARK: - Incremental scan support

    func getChangedFiles(allFiles: [(path: String, mtime: Int)], agent: Agent) -> [(path: String, mtime: Int)] {
        queue.sync {
            guard let db else { return allFiles }
            var changed: [(path: String, mtime: Int)] = []

            var stmt: OpaquePointer?
            let sql = "SELECT mtime FROM file_scan_log WHERE path = ? AND agent = ?"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return allFiles }
            defer { sqlite3_finalize(stmt) }

            for file in allFiles {
                sqlite3_bind_text(stmt, 1, file.path, -1, transient)
                sqlite3_bind_text(stmt, 2, agent.rawValue, -1, transient)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    let storedMtime = Int(sqlite3_column_int64(stmt, 0))
                    if storedMtime == file.mtime {
                        sqlite3_reset(stmt)
                        continue
                    }
                }
                changed.append(file)
                sqlite3_reset(stmt)
            }

            return changed
        }
    }

    func getDeletedFiles(allFiles: [(path: String, mtime: Int)], agent: Agent) -> [String] {
        queue.sync {
            guard let db else { return [] }
            let currentPaths = Set(allFiles.map(\.path))

            var stmt: OpaquePointer?
            let sql = "SELECT path FROM file_scan_log WHERE agent = ?"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, transient)

            var deleted: [String] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(stmt, 0))
                if !currentPaths.contains(path) {
                    deleted.append(path)
                }
            }
            return deleted
        }
    }

    func deleteMessages(files: [String], agent: Agent) {
        guard let db, !files.isEmpty else { return }
        let placeholders = files.map { _ in "?" }.joined(separator: ",")
        var stmt: OpaquePointer?
        let sql = "DELETE FROM parsed_messages WHERE file_path IN (\(placeholders)) AND agent = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        for (i, path) in files.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), path, -1, transient)
        }
        sqlite3_bind_text(stmt, Int32(files.count + 1), agent.rawValue, -1, transient)
        sqlite3_step(stmt)
    }

    func insertMessages(_ messages: [AssistantMessage]) {
        guard let db, !messages.isEmpty else { return }
        var stmt: OpaquePointer?
        let sql = """
            INSERT OR IGNORE INTO parsed_messages (
                dedup_key, agent, file_path, date, session_id, project_path,
                model, input_tokens, output_tokens, cache_creation_tokens, cache_read_tokens
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        for msg in messages {
            sqlite3_bind_text(stmt, 1, msg.dedupKey, -1, transient)
            sqlite3_bind_text(stmt, 2, msg.agent.rawValue, -1, transient)
            sqlite3_bind_text(stmt, 3, msg.filePath, -1, transient)
            sqlite3_bind_text(stmt, 4, msg.date, -1, transient)
            sqlite3_bind_text(stmt, 5, msg.sessionId, -1, transient)
            sqlite3_bind_text(stmt, 6, msg.projectPath, -1, transient)
            sqlite3_bind_text(stmt, 7, msg.model, -1, transient)
            sqlite3_bind_int64(stmt, 8, Int64(msg.inputTokens))
            sqlite3_bind_int64(stmt, 9, Int64(msg.outputTokens))
            sqlite3_bind_int64(stmt, 10, Int64(msg.cacheCreationTokens))
            sqlite3_bind_int64(stmt, 11, Int64(msg.cacheReadTokens))
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
    }

    func upsertMessages(_ messages: [AssistantMessage]) {
        guard let db, !messages.isEmpty else { return }
        var stmt: OpaquePointer?
        let sql = """
            INSERT OR REPLACE INTO parsed_messages (
                dedup_key, agent, file_path, date, session_id, project_path,
                model, input_tokens, output_tokens, cache_creation_tokens, cache_read_tokens
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        for msg in messages {
            sqlite3_bind_text(stmt, 1, msg.dedupKey, -1, transient)
            sqlite3_bind_text(stmt, 2, msg.agent.rawValue, -1, transient)
            sqlite3_bind_text(stmt, 3, msg.filePath, -1, transient)
            sqlite3_bind_text(stmt, 4, msg.date, -1, transient)
            sqlite3_bind_text(stmt, 5, msg.sessionId, -1, transient)
            sqlite3_bind_text(stmt, 6, msg.projectPath, -1, transient)
            sqlite3_bind_text(stmt, 7, msg.model, -1, transient)
            sqlite3_bind_int64(stmt, 8, Int64(msg.inputTokens))
            sqlite3_bind_int64(stmt, 9, Int64(msg.outputTokens))
            sqlite3_bind_int64(stmt, 10, Int64(msg.cacheCreationTokens))
            sqlite3_bind_int64(stmt, 11, Int64(msg.cacheReadTokens))
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
    }

    func rebuildAggregates(agent: Agent) {
        guard let db else { return }
        var delStmt: OpaquePointer?
        let delSQL = "DELETE FROM daily_usage WHERE agent = ?"
        if sqlite3_prepare_v2(db, delSQL, -1, &delStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(delStmt) }
            sqlite3_bind_text(delStmt, 1, agent.rawValue, -1, transient)
            sqlite3_step(delStmt)
        }
        var delStmt2: OpaquePointer?
        let delSQL2 = "DELETE FROM project_usage WHERE agent = ?"
        if sqlite3_prepare_v2(db, delSQL2, -1, &delStmt2, nil) == SQLITE_OK {
            defer { sqlite3_finalize(delStmt2) }
            sqlite3_bind_text(delStmt2, 1, agent.rawValue, -1, transient)
            sqlite3_step(delStmt2)
        }

        // Daily usage
        var dailyStmt: OpaquePointer?
        let dailySQL = """
            SELECT date,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages WHERE agent = ? GROUP BY date
            """
        guard sqlite3_prepare_v2(db, dailySQL, -1, &dailyStmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(dailyStmt) }
        sqlite3_bind_text(dailyStmt, 1, agent.rawValue, -1, transient)

        var upsertStmt: OpaquePointer?
        let upsertSQL = """
            INSERT OR REPLACE INTO daily_usage (
                date, agent, input_tokens, output_tokens, cache_creation_tokens,
                cache_read_tokens, session_count, sessions_json, models_json, projects_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard sqlite3_prepare_v2(db, upsertSQL, -1, &upsertStmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(upsertStmt) }

        while sqlite3_step(dailyStmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(dailyStmt, 0))
            let inputTokens = Int(sqlite3_column_int64(dailyStmt, 1))
            let outputTokens = Int(sqlite3_column_int64(dailyStmt, 2))
            let cacheCreation = Int(sqlite3_column_int64(dailyStmt, 3))
            let cacheRead = Int(sqlite3_column_int64(dailyStmt, 4))

            let sessions = collectDistinct("SELECT DISTINCT session_id FROM parsed_messages WHERE date = ? AND agent = ? AND session_id != ''", date: date, agent: agent)
            let models = collectDistinct("SELECT DISTINCT model FROM parsed_messages WHERE date = ? AND agent = ?", date: date, agent: agent)
            let projects = collectDistinct("SELECT DISTINCT project_path FROM parsed_messages WHERE date = ? AND agent = ? AND project_path != ''", date: date, agent: agent)

            sqlite3_bind_text(upsertStmt, 1, date, -1, transient)
            sqlite3_bind_text(upsertStmt, 2, agent.rawValue, -1, transient)
            sqlite3_bind_int64(upsertStmt, 3, Int64(inputTokens))
            sqlite3_bind_int64(upsertStmt, 4, Int64(outputTokens))
            sqlite3_bind_int64(upsertStmt, 5, Int64(cacheCreation))
            sqlite3_bind_int64(upsertStmt, 6, Int64(cacheRead))
            sqlite3_bind_int64(upsertStmt, 7, Int64(sessions.count))
            bindJSONSet(upsertStmt, index: 8, set: sessions)
            bindJSONSet(upsertStmt, index: 9, set: models)
            bindJSONSet(upsertStmt, index: 10, set: projects)
            sqlite3_step(upsertStmt)
            sqlite3_reset(upsertStmt)
        }

        // Project usage
        var projStmt: OpaquePointer?
        let projSQL = """
            SELECT project_path,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages WHERE agent = ? AND project_path != '' GROUP BY project_path
            """
        guard sqlite3_prepare_v2(db, projSQL, -1, &projStmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(projStmt) }
        sqlite3_bind_text(projStmt, 1, agent.rawValue, -1, transient)

        var projUpsertStmt: OpaquePointer?
        let projUpsertSQL = """
            INSERT OR REPLACE INTO project_usage (
                project_path, agent, input_tokens, output_tokens, cache_creation_tokens,
                cache_read_tokens, session_count, sessions_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard sqlite3_prepare_v2(db, projUpsertSQL, -1, &projUpsertStmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(projUpsertStmt) }

        while sqlite3_step(projStmt) == SQLITE_ROW {
            let projectPath = String(cString: sqlite3_column_text(projStmt, 0))
            let inputTokens = Int(sqlite3_column_int64(projStmt, 1))
            let outputTokens = Int(sqlite3_column_int64(projStmt, 2))
            let cacheCreation = Int(sqlite3_column_int64(projStmt, 3))
            let cacheRead = Int(sqlite3_column_int64(projStmt, 4))

            let sessions = collectDistinct("SELECT DISTINCT session_id FROM parsed_messages WHERE project_path = ? AND agent = ? AND session_id != ''", path: projectPath, agent: agent)

            sqlite3_bind_text(projUpsertStmt, 1, projectPath, -1, transient)
            sqlite3_bind_text(projUpsertStmt, 2, agent.rawValue, -1, transient)
            sqlite3_bind_int64(projUpsertStmt, 3, Int64(inputTokens))
            sqlite3_bind_int64(projUpsertStmt, 4, Int64(outputTokens))
            sqlite3_bind_int64(projUpsertStmt, 5, Int64(cacheCreation))
            sqlite3_bind_int64(projUpsertStmt, 6, Int64(cacheRead))
            sqlite3_bind_int64(projUpsertStmt, 7, Int64(sessions.count))
            bindJSONSet(projUpsertStmt, index: 8, set: sessions)
            sqlite3_step(projUpsertStmt)
            sqlite3_reset(projUpsertStmt)
        }
    }

    func getLastScanTime(agent: Agent) -> Int? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        let sql = "SELECT MAX(scanned_at) FROM file_scan_log WHERE agent = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, agent.rawValue, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let val = sqlite3_column_int64(stmt, 0)
        return val > 0 ? Int(val) : nil
    }

    func applyIncrementalUpdate(
        changedFiles: [(path: String, mtime: Int)],
        deletedFiles: [String],
        newMessages: [AssistantMessage],
        agent: Agent,
        fullReplace: Bool
    ) {
        queue.sync {
            guard let db else { return }
            exec("BEGIN IMMEDIATE")
            defer { exec("COMMIT") }

            deleteMessages(files: deletedFiles, agent: agent)
            if !deletedFiles.isEmpty {
                let delPlaceholders = deletedFiles.map { _ in "?" }.joined(separator: ",")
                var delStmt: OpaquePointer?
                let delSQL = "DELETE FROM file_scan_log WHERE path IN (\(delPlaceholders)) AND agent = ?"
                if sqlite3_prepare_v2(db, delSQL, -1, &delStmt, nil) == SQLITE_OK {
                    defer { sqlite3_finalize(delStmt) }
                    for (i, path) in deletedFiles.enumerated() {
                        sqlite3_bind_text(delStmt, Int32(i + 1), path, -1, transient)
                    }
                    sqlite3_bind_text(delStmt, Int32(deletedFiles.count + 1), agent.rawValue, -1, transient)
                    sqlite3_step(delStmt)
                }
            }

            if fullReplace {
                let changedPaths = changedFiles.map(\.path)
                deleteMessages(files: changedPaths, agent: agent)
                insertMessages(newMessages)
            } else {
                upsertMessages(newMessages)
            }

            rebuildAggregates(agent: agent)
            markFilesScanned(changedFiles, agent: agent)
        }
    }

    func markFilesScanned(_ files: [(path: String, mtime: Int)], agent: Agent) {
        guard let db else { return }
        var stmt: OpaquePointer?
        let sql = "INSERT OR REPLACE INTO file_scan_log (path, agent, mtime, scanned_at) VALUES (?, ?, ?, ?)"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        let now = Int(Date().timeIntervalSince1970)

        for file in files {
            sqlite3_bind_text(stmt, 1, file.path, -1, transient)
            sqlite3_bind_text(stmt, 2, agent.rawValue, -1, transient)
            sqlite3_bind_int64(stmt, 3, Int64(file.mtime))
            sqlite3_bind_int64(stmt, 4, Int64(now))
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
    }

    // MARK: - Daily usage CRUD

    func mergeDailyUsage(_ newUsage: [String: DailyUsage], agent: Agent) {
        guard let db, !newUsage.isEmpty else { return }
        queue.sync {
            let dates = newUsage.keys.sorted()
            let placeholders = dates.map { _ in "?" }.joined(separator: ",")
            var existing = [String: StoredDailyUsage]()

            var selectStmt: OpaquePointer?
            let selectSQL = """
                SELECT date, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, session_count, sessions_json, models_json, projects_json
                FROM daily_usage WHERE date IN (\(placeholders)) AND agent = ?
                """
            guard sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(selectStmt) }
            for (i, date) in dates.enumerated() {
                sqlite3_bind_text(selectStmt, Int32(i + 1), date, -1, transient)
            }
            sqlite3_bind_text(selectStmt, Int32(dates.count + 1), agent.rawValue, -1, transient)

            while sqlite3_step(selectStmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(selectStmt, 0))
                existing[date] = StoredDailyUsage(
                    inputTokens: Int(sqlite3_column_int64(selectStmt, 1)),
                    outputTokens: Int(sqlite3_column_int64(selectStmt, 2)),
                    cacheCreationTokens: Int(sqlite3_column_int64(selectStmt, 3)),
                    cacheReadTokens: Int(sqlite3_column_int64(selectStmt, 4)),
                    sessionCount: Int(sqlite3_column_int64(selectStmt, 5)),
                    sessionsJson: String(cString: sqlite3_column_text(selectStmt, 6)),
                    modelsJson: String(cString: sqlite3_column_text(selectStmt, 7)),
                    projectsJson: String(cString: sqlite3_column_text(selectStmt, 8))
                )
            }

            var upsertStmt: OpaquePointer?
            let upsertSQL = """
                INSERT OR REPLACE INTO daily_usage (
                    date, agent, input_tokens, output_tokens, cache_creation_tokens,
                    cache_read_tokens, session_count, sessions_json, models_json, projects_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            guard sqlite3_prepare_v2(db, upsertSQL, -1, &upsertStmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(upsertStmt) }

            for (date, usage) in newUsage {
                let existingModels: Set<String>
                let existingProjects: Set<String>
                let existingSessions: Set<String>
                if let old = existing[date] {
                    existingModels = (try? JSONDecoder().decode(Set<String>.self, from: Data(old.modelsJson.utf8))) ?? []
                    existingProjects = (try? JSONDecoder().decode(Set<String>.self, from: Data(old.projectsJson.utf8))) ?? []
                    existingSessions = (try? JSONDecoder().decode(Set<String>.self, from: Data(old.sessionsJson.utf8))) ?? []
                } else {
                    existingModels = []
                    existingProjects = []
                    existingSessions = []
                }

                let mergedModels = existingModels.union(usage.models)
                let mergedProjects = existingProjects.union(usage.projects)
                let mergedSessions = existingSessions.union(usage.sessions)

                let inputTokens = (existing[date]?.inputTokens ?? 0) + usage.inputTokens
                let outputTokens = (existing[date]?.outputTokens ?? 0) + usage.outputTokens
                let cacheCreation = (existing[date]?.cacheCreationTokens ?? 0) + usage.cacheCreationTokens
                let cacheRead = (existing[date]?.cacheReadTokens ?? 0) + usage.cacheReadTokens
                let sessionCount = mergedSessions.count

                sqlite3_bind_text(upsertStmt, 1, date, -1, transient)
                sqlite3_bind_text(upsertStmt, 2, agent.rawValue, -1, transient)
                sqlite3_bind_int64(upsertStmt, 3, Int64(inputTokens))
                sqlite3_bind_int64(upsertStmt, 4, Int64(outputTokens))
                sqlite3_bind_int64(upsertStmt, 5, Int64(cacheCreation))
                sqlite3_bind_int64(upsertStmt, 6, Int64(cacheRead))
                sqlite3_bind_int64(upsertStmt, 7, Int64(sessionCount))
                let sessionsData = (try? JSONEncoder().encode(mergedSessions)) ?? Data("[]".utf8)
                sessionsData.withUnsafeBytes { buf in
                    sqlite3_bind_text(upsertStmt, 8, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(sessionsData.count), transient)
                }
                let modelsData = (try? JSONEncoder().encode(mergedModels)) ?? Data("[]".utf8)
                modelsData.withUnsafeBytes { buf in
                    sqlite3_bind_text(upsertStmt, 9, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(modelsData.count), transient)
                }
                let projectsData = (try? JSONEncoder().encode(mergedProjects)) ?? Data("[]".utf8)
                projectsData.withUnsafeBytes { buf in
                    sqlite3_bind_text(upsertStmt, 10, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(projectsData.count), transient)
                }

                sqlite3_step(upsertStmt)
                sqlite3_reset(upsertStmt)
            }
        }
    }

    // Backward-compatible overload
    func mergeDailyUsage(_ newUsage: [String: DailyUsage]) {
        mergeDailyUsage(newUsage, agent: .claudeCode)
    }

    /// Get combined daily usage across all agents with per-agent breakdown
    func getDailyUsageWithBreakdown() -> [String: DailyUsage] {
        queue.sync {
            guard let db else { return [:] }
            var result = [String: DailyUsage]()

            var stmt: OpaquePointer?
            let sql = """
                SELECT date, agent, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, session_count, models_json, projects_json
                FROM daily_usage ORDER BY date
                """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }

            while sqlite3_step(stmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(stmt, 0))
                let agentStr = String(cString: sqlite3_column_text(stmt, 1))
                guard let agent = Agent(rawValue: agentStr) else { continue }

                let inputTokens = Int(sqlite3_column_int64(stmt, 2))
                let outputTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 4))
                let cacheReadTokens = Int(sqlite3_column_int64(stmt, 5))
                let sessionCount = Int(sqlite3_column_int64(stmt, 6))
                let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 7)).utf8))) ?? []
                let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 8)).utf8))) ?? []

                let agentUsage = DailyUsage.AgentDayUsage(
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreationTokens,
                    cacheReadTokens: cacheReadTokens,
                    totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                    sessionCount: sessionCount,
                    models: models
                )

                if var existing = result[date] {
                    existing.inputTokens += inputTokens
                    existing.outputTokens += outputTokens
                    existing.cacheCreationTokens += cacheCreationTokens
                    existing.cacheReadTokens += cacheReadTokens
                    existing.totalTokens += inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
                    existing.sessionCount += sessionCount
                    existing.models.formUnion(models)
                    existing.projects.formUnion(projects)
                    existing.perAgentBreakdown[agent] = agentUsage
                    result[date] = existing
                } else {
                    result[date] = DailyUsage(
                        date: date,
                        inputTokens: inputTokens,
                        outputTokens: outputTokens,
                        cacheCreationTokens: cacheCreationTokens,
                        cacheReadTokens: cacheReadTokens,
                        totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                        sessionCount: sessionCount,
                        sessions: [],
                        models: models,
                        projects: projects,
                        perAgentBreakdown: [agent: agentUsage]
                    )
                }
            }

            return result
        }
    }

    /// Get combined daily usage (backward compatible, no breakdown)
    func getDailyUsage() -> [String: DailyUsage] {
        getDailyUsageWithBreakdown()
    }

    /// Get daily usage for a specific agent
    func getDailyUsage(agent: Agent) -> [String: DailyUsage] {
        queue.sync {
            guard let db else { return [:] }
            var result = [String: DailyUsage]()

            var stmt: OpaquePointer?
            let sql = """
                SELECT date, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, session_count, models_json, projects_json
                FROM daily_usage WHERE agent = ? ORDER BY date
                """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, transient)

            while sqlite3_step(stmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheReadTokens = Int(sqlite3_column_int64(stmt, 4))
                let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 6)).utf8))) ?? []
                let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 7)).utf8))) ?? []

                result[date] = DailyUsage(
                    date: date,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreationTokens,
                    cacheReadTokens: cacheReadTokens,
                    totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                    sessionCount: Int(sqlite3_column_int64(stmt, 5)),
                    sessions: [],
                    models: models,
                    projects: projects,
                    perAgentBreakdown: [:]
                )
            }

            return result
        }
    }

    func fullRebuild() {
        queue.sync {
            guard let db else { return }
            exec("DELETE FROM daily_usage")
            exec("DELETE FROM project_usage")
            exec("DELETE FROM file_scan_log")
            exec("DELETE FROM parsed_messages")
        }
    }

    // MARK: - Project usage CRUD

    func mergeProjectUsage(_ newUsage: [String: ProjectUsage], agent: Agent) {
        guard let db, !newUsage.isEmpty else { return }
        queue.sync {
            let paths = newUsage.keys.sorted()
            let placeholders = paths.map { _ in "?" }.joined(separator: ",")
            var existing = [String: StoredProjectUsage]()

            var selectStmt: OpaquePointer?
            let selectSQL = """
                SELECT project_path, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, session_count, sessions_json
                FROM project_usage WHERE project_path IN (\(placeholders)) AND agent = ?
                """
            guard sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(selectStmt) }
            for (i, path) in paths.enumerated() {
                sqlite3_bind_text(selectStmt, Int32(i + 1), path, -1, transient)
            }
            sqlite3_bind_text(selectStmt, Int32(paths.count + 1), agent.rawValue, -1, transient)

            while sqlite3_step(selectStmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(selectStmt, 0))
                existing[path] = StoredProjectUsage(
                    inputTokens: Int(sqlite3_column_int64(selectStmt, 1)),
                    outputTokens: Int(sqlite3_column_int64(selectStmt, 2)),
                    cacheCreationTokens: Int(sqlite3_column_int64(selectStmt, 3)),
                    cacheReadTokens: Int(sqlite3_column_int64(selectStmt, 4)),
                    sessionCount: Int(sqlite3_column_int64(selectStmt, 5)),
                    sessionsJson: String(cString: sqlite3_column_text(selectStmt, 6))
                )
            }

            var upsertStmt: OpaquePointer?
            let upsertSQL = """
                INSERT OR REPLACE INTO project_usage (
                    project_path, agent, input_tokens, output_tokens, cache_creation_tokens,
                    cache_read_tokens, session_count, sessions_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """
            guard sqlite3_prepare_v2(db, upsertSQL, -1, &upsertStmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(upsertStmt) }

            for (path, usage) in newUsage {
                let existingSessions: Set<String>
                if let old = existing[path] {
                    existingSessions = (try? JSONDecoder().decode(Set<String>.self, from: Data(old.sessionsJson.utf8))) ?? []
                } else {
                    existingSessions = []
                }

                let mergedSessions = existingSessions.union(usage.sessions)
                let inputTokens = (existing[path]?.inputTokens ?? 0) + usage.inputTokens
                let outputTokens = (existing[path]?.outputTokens ?? 0) + usage.outputTokens
                let cacheCreation = (existing[path]?.cacheCreationTokens ?? 0) + usage.cacheCreationTokens
                let cacheRead = (existing[path]?.cacheReadTokens ?? 0) + usage.cacheReadTokens
                let sessionCount = mergedSessions.count

                sqlite3_bind_text(upsertStmt, 1, path, -1, transient)
                sqlite3_bind_text(upsertStmt, 2, agent.rawValue, -1, transient)
                sqlite3_bind_int64(upsertStmt, 3, Int64(inputTokens))
                sqlite3_bind_int64(upsertStmt, 4, Int64(outputTokens))
                sqlite3_bind_int64(upsertStmt, 5, Int64(cacheCreation))
                sqlite3_bind_int64(upsertStmt, 6, Int64(cacheRead))
                sqlite3_bind_int64(upsertStmt, 7, Int64(sessionCount))
                let sessionsData = (try? JSONEncoder().encode(mergedSessions)) ?? Data("[]".utf8)
                sessionsData.withUnsafeBytes { buf in
                    sqlite3_bind_text(upsertStmt, 8, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(sessionsData.count), transient)
                }

                sqlite3_step(upsertStmt)
                sqlite3_reset(upsertStmt)
            }
        }
    }

    func getProjectUsage(agent: Agent?) -> [ProjectUsage] {
        queue.sync {
            guard let db else { return [] }

            if let agent {
                var result = [ProjectUsage]()
                var stmt: OpaquePointer?
                let sql = """
                    SELECT project_path, input_tokens, output_tokens, cache_creation_tokens,
                           cache_read_tokens, session_count, sessions_json
                    FROM project_usage WHERE agent = ?
                    """
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, agent.rawValue, -1, transient)

                while sqlite3_step(stmt) == SQLITE_ROW {
                    let path = String(cString: sqlite3_column_text(stmt, 0))
                    let sessions: Set<String> = (try? JSONDecoder().decode(
                        Set<String>.self,
                        from: Data(String(cString: sqlite3_column_text(stmt, 6)).utf8)
                    )) ?? []
                    result.append(ProjectUsage(
                        projectPath: path,
                        inputTokens: Int(sqlite3_column_int64(stmt, 1)),
                        outputTokens: Int(sqlite3_column_int64(stmt, 2)),
                        cacheCreationTokens: Int(sqlite3_column_int64(stmt, 3)),
                        cacheReadTokens: Int(sqlite3_column_int64(stmt, 4)),
                        totalTokens: Int(sqlite3_column_int64(stmt, 1))
                            + Int(sqlite3_column_int64(stmt, 2))
                            + Int(sqlite3_column_int64(stmt, 3))
                            + Int(sqlite3_column_int64(stmt, 4)),
                        sessionCount: Int(sqlite3_column_int64(stmt, 5)),
                        sessions: sessions
                    ))
                }

                return result.sorted { $0.totalTokens > $1.totalTokens }
            }

            var grouped = [String: ProjectUsage]()
            var stmt: OpaquePointer?
            let sql = """
                SELECT project_path, agent, input_tokens, output_tokens,
                       cache_creation_tokens, cache_read_tokens, session_count, sessions_json
                FROM project_usage ORDER BY project_path
                """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            while sqlite3_step(stmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 2))
                let outputTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 4))
                let cacheReadTokens = Int(sqlite3_column_int64(stmt, 5))
                let sessions: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 7)).utf8))) ?? []

                if var existing = grouped[path] {
                    existing.inputTokens += inputTokens
                    existing.outputTokens += outputTokens
                    existing.cacheCreationTokens += cacheCreationTokens
                    existing.cacheReadTokens += cacheReadTokens
                    existing.totalTokens += inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
                    existing.sessionCount += Int(sqlite3_column_int64(stmt, 6))
                    existing.sessions.formUnion(sessions)
                    grouped[path] = existing
                } else {
                    grouped[path] = ProjectUsage(
                        projectPath: path,
                        inputTokens: inputTokens,
                        outputTokens: outputTokens,
                        cacheCreationTokens: cacheCreationTokens,
                        cacheReadTokens: cacheReadTokens,
                        totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                        sessionCount: Int(sqlite3_column_int64(stmt, 6)),
                        sessions: sessions
                    )
                }
            }

            return grouped.values.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    // MARK: - Private

    private func exec(_ sql: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    private func collectDistinct(_ sql: String, date: String, agent: Agent) -> Set<String> {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, date, -1, transient)
        sqlite3_bind_text(stmt, 2, agent.rawValue, -1, transient)
        var result = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.insert(String(cString: sqlite3_column_text(stmt, 0)))
        }
        return result
    }

    private func collectDistinct(_ sql: String, path: String, agent: Agent) -> Set<String> {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, path, -1, transient)
        sqlite3_bind_text(stmt, 2, agent.rawValue, -1, transient)
        var result = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.insert(String(cString: sqlite3_column_text(stmt, 0)))
        }
        return result
    }

    private func bindJSONSet(_ stmt: OpaquePointer?, index: Int32, set: Set<String>) {
        let data = (try? JSONEncoder().encode(set)) ?? Data("[]".utf8)
        data.withUnsafeBytes { buf in
            sqlite3_bind_text(stmt, index, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(data.count), transient)
        }
    }
}

private struct StoredDailyUsage {
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    let sessionCount: Int
    let sessionsJson: String
    let modelsJson: String
    let projectsJson: String
}

private struct StoredProjectUsage {
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    let sessionCount: Int
    let sessionsJson: String
}
