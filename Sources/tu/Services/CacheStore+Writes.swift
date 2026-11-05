import Foundation
import SQLite3

enum CacheStoreError: LocalizedError {
    case databaseNotOpen
    case transactionFailed(reason: String)

    var errorDescription: String? {
        switch self {
        case .databaseNotOpen:
            return "Cache database is not open"
        case .transactionFailed:
            return "Cache write failed"
        }
    }
}

extension CacheStore {
    // Fuses changed/deleted detection so the refresh hot path pays one
    // queue.sync and one scan-log read instead of three.
    func scanChanges(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)],
        agent: Agent
    ) -> (changedMessageFiles: [(path: String, mtime: Int)],
          changedMetadataFiles: [(path: String, mtime: Int)],
          deletedFiles: [String]) {
        queue.sync {
            guard let db else {
                return (messageFiles, metadataFiles, [])
            }
            let stored = scanLogPathsWithMtime(for: agent, db: db)
            let changedMessageFiles = messageFiles.filter { stored[$0.path] != $0.mtime }
            let changedMetadataFiles = metadataFiles.filter { stored[$0.path] != $0.mtime }
            var currentPaths = Set(messageFiles.map(\.path))
            currentPaths.formUnion(metadataFiles.map(\.path))
            let deletedFiles = stored.keys.filter { !currentPaths.contains($0) }
            return (changedMessageFiles, changedMetadataFiles, deletedFiles)
        }
    }

    // Caller must hold the queue; reads db directly.
    private func scanLogPathsWithMtime(for agent: Agent, db: OpaquePointer) -> [String: Int] {
        var stored = [String: Int]()
        var stmt: OpaquePointer?
        let sql = "SELECT path, mtime FROM file_scan_log WHERE agent = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return stored }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)
        while sqlite3_step(stmt) == SQLITE_ROW {
            let path = String(cString: sqlite3_column_text(stmt, 0))
            let mtime = Int(sqlite3_column_int64(stmt, 1))
            stored[path] = mtime
        }
        return stored
    }

    private func deleteFrom(table: String, column: String, values: [String], agent: Agent) {
        guard !values.isEmpty else { return }
        let placeholders = values.map { _ in "?" }.joined(separator: ",")
        let sql = "DELETE FROM \(table) WHERE \(column) IN (\(placeholders)) AND agent = ?"
        guard let stmt = prepare(sql) else { return }
        defer { sqlite3_finalize(stmt) }
        for (i, v) in values.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), v, -1, sqliteTransient)
        }
        sqlite3_bind_text(stmt, Int32(values.count + 1), agent.rawValue, -1, sqliteTransient)
        sqlite3_step(stmt)
    }

    func deleteMessages(files: [String], agent: Agent) {
        deleteFrom(table: "parsed_messages", column: "file_path", values: files, agent: agent)
    }

    func insertMessages(_ messages: [AssistantMessage]) {
        writeMessages(messages, conflictClause: "INSERT OR IGNORE")
    }

    func upsertMessages(_ messages: [AssistantMessage]) {
        writeMessages(messages, conflictClause: "INSERT OR REPLACE")
    }

    private func writeMessages(_ messages: [AssistantMessage], conflictClause: String) {
        guard !messages.isEmpty else { return }
        let sql = """
            \(conflictClause) INTO parsed_messages (
                dedup_key, agent, file_path, date, hour, session_id, project_path,
                model, input_tokens, output_tokens, cache_creation_tokens, cache_read_tokens,
                timestamp, normalized_model
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard let stmt = prepare(sql) else { return }
        defer { sqlite3_finalize(stmt) }

        for msg in messages {
            sqlite3_bind_text(stmt, 1, msg.dedupKey, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 2, msg.agent.rawValue, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 3, msg.filePath, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 4, msg.date, -1, sqliteTransient)
            sqlite3_bind_int64(stmt, 5, Int64(msg.hour))
            sqlite3_bind_text(stmt, 6, msg.sessionId, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 7, msg.projectPath, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 8, msg.model, -1, sqliteTransient)
            sqlite3_bind_int64(stmt, 9, Int64(msg.inputTokens))
            sqlite3_bind_int64(stmt, 10, Int64(msg.outputTokens))
            sqlite3_bind_int64(stmt, 11, Int64(msg.cacheCreationTokens))
            sqlite3_bind_int64(stmt, 12, Int64(msg.cacheReadTokens))
            sqlite3_bind_double(stmt, 13, msg.timestamp)
            sqlite3_bind_text(stmt, 14, PricingEngine.normalize(msg.model), -1, sqliteTransient)
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
    }

    func lastScanTime(agent: Agent) -> Int? {
        queue.sync {
            guard let db else { return nil }
            var stmt: OpaquePointer?
            let sql = "SELECT MAX(scanned_at) FROM file_scan_log WHERE agent = ?"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            let val = sqlite3_column_int64(stmt, 0)
            return val > 0 ? Int(val) : nil
        }
    }

    func applyIncrementalUpdate(
        changedFiles: [(path: String, mtime: Int)],
        deletedFiles: [String],
        newMessages: [AssistantMessage],
        agent: Agent,
        fullReplace: Bool
    ) throws {
        try queue.sync {
            guard db != nil else { throw CacheStoreError.databaseNotOpen }
            // Acquire write lock up front so concurrent refreshes serialize rather than deadlock.
            try execThrowing("BEGIN IMMEDIATE")
            var committed = false
            defer {
                if !committed { exec("ROLLBACK") }
            }

            // Source logs have independent retention policies; forget only their scan
            // bookkeeping so expired files never erase previously parsed usage.
            deleteFrom(table: "file_scan_log", column: "path", values: deletedFiles, agent: agent)

            if fullReplace {
                let changedPaths = changedFiles.map(\.path)
                deleteMessages(files: changedPaths, agent: agent)
                insertMessages(newMessages)
            } else {
                upsertMessages(newMessages)
            }

            if !changedFiles.isEmpty || !newMessages.isEmpty {
                rebuildAggregates(agent: agent)
            }
            markFilesScannedUnlocked(changedFiles, agent: agent)
            try execThrowing("COMMIT")
            committed = true
        }
    }

    // Throwing variant of `exec` for transaction control. Non-transaction callers
    // continue to use the swallowing `exec` so PRAGMA / schema-setup failures
    // don't crash the app on a corrupt install.
    private func execThrowing(_ sql: String) throws {
        guard let db else { throw CacheStoreError.databaseNotOpen }
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let reason = errMsg.map { String(cString: $0) } ?? "rc=\(rc)"
            if let errMsg { sqlite3_free(errMsg) }
            Self.logger.error("Exec failed: \(sql) — \(reason)")
            throw CacheStoreError.transactionFailed(reason: "\(sql) failed: \(reason)")
        }
    }

    func markFilesScanned(_ files: [(path: String, mtime: Int)], agent: Agent) {
        queue.sync {
            markFilesScannedUnlocked(files, agent: agent)
        }
    }

    private func markFilesScannedUnlocked(_ files: [(path: String, mtime: Int)], agent: Agent) {
        let sql = "INSERT OR REPLACE INTO file_scan_log (path, agent, mtime, scanned_at) VALUES (?, ?, ?, ?)"
        guard let stmt = prepare(sql) else { return }
        defer { sqlite3_finalize(stmt) }
        let now = Int(Date.now.timeIntervalSince1970)

        for file in files {
            sqlite3_bind_text(stmt, 1, file.path, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 2, agent.rawValue, -1, sqliteTransient)
            sqlite3_bind_int64(stmt, 3, Int64(file.mtime))
            sqlite3_bind_int64(stmt, 4, Int64(now))
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
    }

    func insertSessionMeta(_ meta: [SessionMeta]) {
        guard !meta.isEmpty else { return }
        queue.sync {
            let sql = """
                INSERT INTO session_meta (session_id, agent, title, captured_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(session_id, agent) DO UPDATE SET
                    title = excluded.title,
                    captured_at = excluded.captured_at
                WHERE excluded.captured_at >= session_meta.captured_at
                """
            guard let stmt = prepare(sql) else { return }
            defer { sqlite3_finalize(stmt) }
            for row in meta {
                sqlite3_bind_text(stmt, 1, row.sessionId, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 2, row.agent.rawValue, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 3, row.title, -1, sqliteTransient)
                sqlite3_bind_double(stmt, 4, row.capturedAt)
                sqlite3_step(stmt)
                sqlite3_reset(stmt)
            }
        }
    }
}
