import Foundation
import SQLite3
import os

// SQLITE_TRANSIENT
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class CacheStore: @unchecked Sendable {
    private let db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.tu.cachestore")

    private static let logger = Logger(subsystem: "com.tu", category: "CacheStore")

    init(dbPath: String? = nil) {
        let path = dbPath ?? {
            let dbDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/tu")
            try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
            return dbDir.appendingPathComponent("cache.db").path
        }()

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let db else {
            Self.logger.fault("Failed to open database at \(path)")
            self.db = nil
            return
        }
        self.db = db
        if dbPath == nil { sqlite3_busy_timeout(db, 5000) }
        createSchema()
        backfillNormalizedModel()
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
            request_count INTEGER NOT NULL DEFAULT 0,
            session_count INTEGER NOT NULL DEFAULT 0,
            active_hours INTEGER NOT NULL DEFAULT 0,
            cost_usd REAL NOT NULL DEFAULT 0,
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
            request_count INTEGER NOT NULL DEFAULT 0,
            session_count INTEGER NOT NULL DEFAULT 0,
            cost_usd REAL NOT NULL DEFAULT 0,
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
        )
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_file ON parsed_messages (file_path, agent)")
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_hourly ON parsed_messages (date, agent, hour)")
        exec("CREATE INDEX IF NOT EXISTS idx_parsed_messages_model ON parsed_messages (agent, model)")
        exec("ALTER TABLE parsed_messages ADD COLUMN normalized_model TEXT NOT NULL DEFAULT ''")
        exec("ALTER TABLE daily_usage ADD COLUMN cost_usd REAL NOT NULL DEFAULT 0")
        exec("ALTER TABLE project_usage ADD COLUMN cost_usd REAL NOT NULL DEFAULT 0")
    }

    // MARK: - Incremental scan support

    private func backfillNormalizedModel() {
        guard let db else { return }
        // Get distinct model names that haven't been normalized yet
        var stmt: OpaquePointer?
        let sql = "SELECT DISTINCT model FROM parsed_messages WHERE normalized_model = '' AND model != ''"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        var updates: [(String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let model = String(cString: sqlite3_column_text(stmt, 0))
            updates.append((model, PricingEngine.normalize(model)))
        }

        guard !updates.isEmpty else { return }
        let updateSQL = "UPDATE parsed_messages SET normalized_model = ? WHERE model = ?"
        guard let updateStmt = prepare(updateSQL) else { return }
        defer { sqlite3_finalize(updateStmt) }

        for (model, normalized) in updates {
            sqlite3_bind_text(updateStmt, 1, normalized, -1, sqliteTransient)
            sqlite3_bind_text(updateStmt, 2, model, -1, sqliteTransient)
            sqlite3_step(updateStmt)
            sqlite3_reset(updateStmt)
        }
    }

    func getChangedFiles(allFiles: [(path: String, mtime: Int)], agent: Agent) -> [(path: String, mtime: Int)] {
        queue.sync {
            guard let db else { return allFiles }
            var stored = [String: Int]()
            var stmt: OpaquePointer?
            let sql = "SELECT path, mtime FROM file_scan_log WHERE agent = ?"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return allFiles }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(stmt, 0))
                let mtime = Int(sqlite3_column_int64(stmt, 1))
                stored[path] = mtime
            }
            return allFiles.filter { stored[$0.path] != $0.mtime }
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
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)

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

    func rebuildAggregates(agent: Agent) {
        guard let db else { return }
        if let delStmt = prepare("DELETE FROM daily_usage WHERE agent = ?") {
            defer { sqlite3_finalize(delStmt) }
            sqlite3_bind_text(delStmt, 1, agent.rawValue, -1, sqliteTransient)
            sqlite3_step(delStmt)
        }
        if let delStmt2 = prepare("DELETE FROM project_usage WHERE agent = ?") {
            defer { sqlite3_finalize(delStmt2) }
            sqlite3_bind_text(delStmt2, 1, agent.rawValue, -1, sqliteTransient)
            sqlite3_step(delStmt2)
        }

        // Compute active hours per date
        var activeHoursMap = [String: Int]()
        let activeSQL = """
            SELECT date, COUNT(DISTINCT hour) as active_hours
            FROM parsed_messages
            WHERE agent = ? AND session_id != ''
            GROUP BY date
            """
        if let activeStmt = prepare(activeSQL) {
            sqlite3_bind_text(activeStmt, 1, agent.rawValue, -1, sqliteTransient)
            while sqlite3_step(activeStmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(activeStmt, 0))
                let hours = Int(sqlite3_column_int64(activeStmt, 1))
                activeHoursMap[date] = hours
            }
            sqlite3_finalize(activeStmt)
        }

        // Daily usage — GROUP_CONCAT collects sets in the same query
        let dailySQL = """
            SELECT date,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens),
                   COUNT(*),
                   GROUP_CONCAT(DISTINCT CASE WHEN session_id != '' THEN session_id END),
                   GROUP_CONCAT(DISTINCT model),
                   GROUP_CONCAT(DISTINCT CASE WHEN project_path != '' THEN project_path END)
            FROM parsed_messages WHERE agent = ? GROUP BY date
            """
        guard let dailyStmt = prepare(dailySQL) else { return }
        defer { sqlite3_finalize(dailyStmt) }
        sqlite3_bind_text(dailyStmt, 1, agent.rawValue, -1, sqliteTransient)

        let upsertSQL = """
            INSERT OR REPLACE INTO daily_usage (
                date, agent, input_tokens, output_tokens, cache_creation_tokens,
                cache_read_tokens, request_count, session_count, active_hours,
                sessions_json, models_json, projects_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard let upsertStmt = prepare(upsertSQL) else { return }
        defer { sqlite3_finalize(upsertStmt) }

        while sqlite3_step(dailyStmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(dailyStmt, 0))
            let requestCount = Int(sqlite3_column_int64(dailyStmt, 5))
            let sessions = parseCSVColumn(dailyStmt, column: 6)
            let models = parseCSVColumn(dailyStmt, column: 7)
            let projects = parseCSVColumn(dailyStmt, column: 8)

            sqlite3_bind_text(upsertStmt, 1, date, -1, sqliteTransient)
            sqlite3_bind_text(upsertStmt, 2, agent.rawValue, -1, sqliteTransient)
            sqlite3_bind_int64(upsertStmt, 3, sqlite3_column_int64(dailyStmt, 1))
            sqlite3_bind_int64(upsertStmt, 4, sqlite3_column_int64(dailyStmt, 2))
            sqlite3_bind_int64(upsertStmt, 5, sqlite3_column_int64(dailyStmt, 3))
            sqlite3_bind_int64(upsertStmt, 6, sqlite3_column_int64(dailyStmt, 4))
            sqlite3_bind_int64(upsertStmt, 7, Int64(requestCount))
            sqlite3_bind_int64(upsertStmt, 8, Int64(sessions.count))
            sqlite3_bind_int64(upsertStmt, 9, Int64(activeHoursMap[date] ?? 0))
            bindJSONSet(upsertStmt, index: 10, set: sessions)
            bindJSONSet(upsertStmt, index: 11, set: models)
            bindJSONSet(upsertStmt, index: 12, set: projects)
            sqlite3_step(upsertStmt)
            sqlite3_reset(upsertStmt)
        }

        // Project usage
        let projSQL = """
            SELECT project_path,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens),
                   COUNT(*),
                   GROUP_CONCAT(DISTINCT CASE WHEN session_id != '' THEN session_id END)
            FROM parsed_messages WHERE agent = ? AND project_path != '' GROUP BY project_path
            """
        guard let projStmt = prepare(projSQL) else { return }
        defer { sqlite3_finalize(projStmt) }
        sqlite3_bind_text(projStmt, 1, agent.rawValue, -1, sqliteTransient)

        let projUpsertSQL = """
            INSERT OR REPLACE INTO project_usage (
                project_path, agent, input_tokens, output_tokens, cache_creation_tokens,
                cache_read_tokens, request_count, session_count, sessions_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        guard let projUpsertStmt = prepare(projUpsertSQL) else { return }
        defer { sqlite3_finalize(projUpsertStmt) }

        while sqlite3_step(projStmt) == SQLITE_ROW {
            let projectPath = String(cString: sqlite3_column_text(projStmt, 0))
            let requestCount = Int(sqlite3_column_int64(projStmt, 5))
            let sessions = parseCSVColumn(projStmt, column: 6)

            sqlite3_bind_text(projUpsertStmt, 1, projectPath, -1, sqliteTransient)
            sqlite3_bind_text(projUpsertStmt, 2, agent.rawValue, -1, sqliteTransient)
            sqlite3_bind_int64(projUpsertStmt, 3, sqlite3_column_int64(projStmt, 1))
            sqlite3_bind_int64(projUpsertStmt, 4, sqlite3_column_int64(projStmt, 2))
            sqlite3_bind_int64(projUpsertStmt, 5, sqlite3_column_int64(projStmt, 3))
            sqlite3_bind_int64(projUpsertStmt, 6, sqlite3_column_int64(projStmt, 4))
            sqlite3_bind_int64(projUpsertStmt, 7, Int64(requestCount))
            sqlite3_bind_int64(projUpsertStmt, 8, Int64(sessions.count))
            bindJSONSet(projUpsertStmt, index: 9, set: sessions)
            sqlite3_step(projUpsertStmt)
            sqlite3_reset(projUpsertStmt)
        }

        // Cost computation — group by date/project + normalized_model
        let costDailySQL = """
            SELECT date, normalized_model,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages WHERE agent = ? AND normalized_model != ''
            GROUP BY date, normalized_model
            """
        if let costStmt = prepare(costDailySQL) {
            sqlite3_bind_text(costStmt, 1, agent.rawValue, -1, sqliteTransient)

            var dateCosts = [String: Double]()
            while sqlite3_step(costStmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(costStmt, 0))
                let normalizedModel = String(cString: sqlite3_column_text(costStmt, 1))
                let input = Int(sqlite3_column_int64(costStmt, 2))
                let output = Int(sqlite3_column_int64(costStmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(costStmt, 4))
                let cacheRead = Int(sqlite3_column_int64(costStmt, 5))
                let cost = PricingEngine.shared.cost(
                    input: input, output: output,
                    cacheCreation: cacheCreate, cacheRead: cacheRead,
                    model: normalizedModel
                )
                dateCosts[date, default: 0] += cost
            }
            sqlite3_finalize(costStmt)

            if let updateStmt = prepare("UPDATE daily_usage SET cost_usd = ? WHERE date = ? AND agent = ?") {
                defer { sqlite3_finalize(updateStmt) }
                for (date, cost) in dateCosts {
                    sqlite3_bind_double(updateStmt, 1, cost)
                    sqlite3_bind_text(updateStmt, 2, date, -1, sqliteTransient)
                    sqlite3_bind_text(updateStmt, 3, agent.rawValue, -1, sqliteTransient)
                    sqlite3_step(updateStmt)
                    sqlite3_reset(updateStmt)
                }
            }
        }

        let costProjSQL = """
            SELECT project_path, normalized_model,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages WHERE agent = ? AND project_path != '' AND normalized_model != ''
            GROUP BY project_path, normalized_model
            """
        if let costStmt = prepare(costProjSQL) {
            sqlite3_bind_text(costStmt, 1, agent.rawValue, -1, sqliteTransient)

            var projCosts = [String: Double]()
            while sqlite3_step(costStmt) == SQLITE_ROW {
                let projectPath = String(cString: sqlite3_column_text(costStmt, 0))
                let normalizedModel = String(cString: sqlite3_column_text(costStmt, 1))
                let input = Int(sqlite3_column_int64(costStmt, 2))
                let output = Int(sqlite3_column_int64(costStmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(costStmt, 4))
                let cacheRead = Int(sqlite3_column_int64(costStmt, 5))
                let cost = PricingEngine.shared.cost(
                    input: input, output: output,
                    cacheCreation: cacheCreate, cacheRead: cacheRead,
                    model: normalizedModel
                )
                projCosts[projectPath, default: 0] += cost
            }
            sqlite3_finalize(costStmt)

            if let updateStmt = prepare("UPDATE project_usage SET cost_usd = ? WHERE project_path = ? AND agent = ?") {
                defer { sqlite3_finalize(updateStmt) }
                for (projectPath, cost) in projCosts {
                    sqlite3_bind_double(updateStmt, 1, cost)
                    sqlite3_bind_text(updateStmt, 2, projectPath, -1, sqliteTransient)
                    sqlite3_bind_text(updateStmt, 3, agent.rawValue, -1, sqliteTransient)
                    sqlite3_step(updateStmt)
                    sqlite3_reset(updateStmt)
                }
            }
        }
    }

    func getLastScanTime(agent: Agent) -> Int? {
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
            deleteFrom(table: "file_scan_log", column: "path", values: deletedFiles, agent: agent)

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

    // MARK: - Daily usage read

    func getDailyUsageWithBreakdown() -> [String: DailyUsage] {
        queue.sync {
            guard let db else { return [:] }
            var result = [String: DailyUsage]()

            var stmt: OpaquePointer?
            let sql = """
                SELECT date, agent, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, request_count, session_count, active_hours,
                       cost_usd, models_json, projects_json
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
                let requestCount = Int(sqlite3_column_int64(stmt, 6))
                let sessionCount = Int(sqlite3_column_int64(stmt, 7))
                let activeHours = Int(sqlite3_column_int64(stmt, 8))
                let costUSD = sqlite3_column_double(stmt, 9)
                let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 10)).utf8))) ?? []
                let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 11)).utf8))) ?? []

                let agentUsage = DailyUsage.AgentDayUsage(
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreationTokens,
                    cacheReadTokens: cacheReadTokens,
                    totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                    sessionCount: sessionCount,
                    requestCount: requestCount,
                    activeHours: activeHours,
                    models: models,
                    costUSD: costUSD
                )

                if var existing = result[date] {
                    existing.inputTokens += inputTokens
                    existing.outputTokens += outputTokens
                    existing.cacheCreationTokens += cacheCreationTokens
                    existing.cacheReadTokens += cacheReadTokens
                    existing.totalTokens += inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
                    existing.sessionCount += sessionCount
                    existing.requestCount += requestCount
                    existing.costUSD += costUSD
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
                        requestCount: requestCount,
                        activeHours: 0,
                        sessions: [],
                        models: models,
                        projects: projects,
                        perAgentBreakdown: [agent: agentUsage],
                        costUSD: costUSD
                    )
                }
            }

            // Compute union of active hours across all agents
            var unionActiveHours = [String: Int]()
            let unionSQL = """
                SELECT date, COUNT(DISTINCT hour) as active_hours
                FROM parsed_messages WHERE session_id != ''
                GROUP BY date
                """
            if let unionStmt = prepare(unionSQL) {
                while sqlite3_step(unionStmt) == SQLITE_ROW {
                    let date = String(cString: sqlite3_column_text(unionStmt, 0))
                    unionActiveHours[date] = Int(sqlite3_column_int64(unionStmt, 1))
                }
                sqlite3_finalize(unionStmt)
            }
            for (date, _) in result {
                result[date]?.activeHours = unionActiveHours[date] ?? 0
            }

            return result
        }
    }

    func getDailyUsage(agent: Agent) -> [String: DailyUsage] {
        queue.sync {
            guard let db else { return [:] }
            var result = [String: DailyUsage]()

            var stmt: OpaquePointer?
            let sql = """
                SELECT date, input_tokens, output_tokens, cache_creation_tokens,
                       cache_read_tokens, request_count, session_count, active_hours,
                       cost_usd, models_json, projects_json
                FROM daily_usage WHERE agent = ? ORDER BY date
                """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)

            while sqlite3_step(stmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheReadTokens = Int(sqlite3_column_int64(stmt, 4))
                let requestCount = Int(sqlite3_column_int64(stmt, 5))
                let sessionCount = Int(sqlite3_column_int64(stmt, 6))
                let activeHours = Int(sqlite3_column_int64(stmt, 7))
                let costUSD = sqlite3_column_double(stmt, 8)
                let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 9)).utf8))) ?? []
                let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 10)).utf8))) ?? []

                result[date] = DailyUsage(
                    date: date,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreationTokens,
                    cacheReadTokens: cacheReadTokens,
                    totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
                    sessionCount: sessionCount,
                    requestCount: requestCount,
                    activeHours: activeHours,
                    sessions: [],
                    models: models,
                    projects: projects,
                    perAgentBreakdown: [:],
                    costUSD: costUSD
                )
            }

            return result
        }
    }

    func fullRebuild() {
        queue.sync {
            guard let db else { return }
            exec("DELETE FROM file_scan_log")
        }
    }

    // MARK: - Project usage read

    func getProjectUsage(agent: Agent?) -> [ProjectUsage] {
        queue.sync {
            guard let db else { return [] }

            if let agent {
                var result = [ProjectUsage]()
                var stmt: OpaquePointer?
                let sql = """
                    SELECT project_path, input_tokens, output_tokens, cache_creation_tokens,
                           cache_read_tokens, request_count, session_count, cost_usd, sessions_json
                    FROM project_usage WHERE agent = ?
                    """
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)

                while sqlite3_step(stmt) == SQLITE_ROW {
                    let path = String(cString: sqlite3_column_text(stmt, 0))
                    let costUSD = sqlite3_column_double(stmt, 7)
                    let sessions: Set<String> = (try? JSONDecoder().decode(
                        Set<String>.self,
                        from: Data(String(cString: sqlite3_column_text(stmt, 8)).utf8)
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
                        requestCount: Int(sqlite3_column_int64(stmt, 5)),
                        sessionCount: Int(sqlite3_column_int64(stmt, 6)),
                        sessions: sessions,
                        costUSD: costUSD
                    ))
                }

                return result.sorted { $0.totalTokens > $1.totalTokens }
            }

            var grouped = [String: ProjectUsage]()
            var stmt: OpaquePointer?
            let sql = """
                SELECT project_path, agent, input_tokens, output_tokens,
                       cache_creation_tokens, cache_read_tokens, request_count,
                       session_count, cost_usd, sessions_json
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
                let requestCount = Int(sqlite3_column_int64(stmt, 6))
                let costUSD = sqlite3_column_double(stmt, 9)
                let sessions: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 10)).utf8))) ?? []

                if var existing = grouped[path] {
                    existing.inputTokens += inputTokens
                    existing.outputTokens += outputTokens
                    existing.cacheCreationTokens += cacheCreationTokens
                    existing.cacheReadTokens += cacheReadTokens
                    existing.totalTokens += inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
                    existing.requestCount += requestCount
                    existing.sessionCount += Int(sqlite3_column_int64(stmt, 7))
                    existing.costUSD += costUSD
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
                        requestCount: requestCount,
                        sessionCount: Int(sqlite3_column_int64(stmt, 7)),
                        sessions: sessions,
                        costUSD: costUSD
                    )
                }
            }

            return grouped.values.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    // MARK: - Model usage read

    func getModelUsage(agent: Agent?) -> [ModelUsage] {
        queue.sync {
            guard let db else { return [] }

            var sql = """
                SELECT model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens)
                FROM parsed_messages WHERE model != ''
                """
            if agent != nil { sql += " AND agent = ?" }
            sql += " GROUP BY model ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            if let agent {
                sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)
            }

            var result = [ModelUsage]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let model = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 3))
                let cacheRead = Int(sqlite3_column_int64(stmt, 4))
                let cost = PricingEngine.shared.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreate, cacheRead: cacheRead,
                    model: model
                )
                result.append(ModelUsage(
                    model: model,
                    totalTokens: inputTokens + outputTokens + cacheCreate + cacheRead,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreate,
                    cacheReadTokens: cacheRead,
                    costUSD: cost
                ))
            }
            return result
        }
    }

    // MARK: - Hourly usage read

    func getHourlyUsage(date: String, agent: Agent?) -> [HourlyUsage] {
        queue.sync {
            guard let db else { return [] }

            let sql: String
            if let agent {
                sql = """
                    SELECT hour, normalized_model,
                           SUM(input_tokens), SUM(output_tokens),
                           SUM(cache_creation_tokens), SUM(cache_read_tokens),
                           COUNT(*)
                    FROM parsed_messages WHERE date = ? AND agent = ?
                    GROUP BY hour, normalized_model ORDER BY hour
                    """
            } else {
                sql = """
                    SELECT hour, normalized_model,
                           SUM(input_tokens), SUM(output_tokens),
                           SUM(cache_creation_tokens), SUM(cache_read_tokens),
                           COUNT(*)
                    FROM parsed_messages WHERE date = ?
                    GROUP BY hour, normalized_model ORDER BY hour
                    """
            }

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, date, -1, sqliteTransient)
            if let agent {
                sqlite3_bind_text(stmt, 2, agent.rawValue, -1, sqliteTransient)
            }

            // Aggregate by hour, computing cost per (hour, normalized_model) group
            var hourlyMap = [Int: (input: Int, output: Int, cacheCreate: Int, cacheRead: Int, requests: Int, cost: Double)]()

            while sqlite3_step(stmt) == SQLITE_ROW {
                let hour = Int(sqlite3_column_int64(stmt, 0))
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 1))
                let input = Int(sqlite3_column_int64(stmt, 2))
                let output = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
                let cacheRead = Int(sqlite3_column_int64(stmt, 5))
                let requests = Int(sqlite3_column_int64(stmt, 6))
                let cost = PricingEngine.shared.cost(
                    input: input, output: output,
                    cacheCreation: cacheCreate, cacheRead: cacheRead,
                    model: normalizedModel
                )

                if var existing = hourlyMap[hour] {
                    existing.input += input
                    existing.output += output
                    existing.cacheCreate += cacheCreate
                    existing.cacheRead += cacheRead
                    existing.requests += requests
                    existing.cost += cost
                    hourlyMap[hour] = existing
                } else {
                    hourlyMap[hour] = (input, output, cacheCreate, cacheRead, requests, cost)
                }
            }

            return hourlyMap.map { hour, data in
                var usage = HourlyUsage(
                    hour: hour,
                    inputTokens: data.input,
                    outputTokens: data.output,
                    cacheCreationTokens: data.cacheCreate,
                    cacheReadTokens: data.cacheRead,
                    requestCount: data.requests
                )
                usage.costUSD = data.cost
                return usage
            }.sorted { $0.hour < $1.hour }
        }
    }

    // MARK: - Private

    private func exec(_ sql: String) {
        guard let db else { return }
        guard let stmt = prepare(sql) else { return }
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            Self.logger.error("Prepare failed: \(sql) — \(String(cString: sqlite3_errmsg(db)))")
            return nil
        }
        return stmt
    }

    private func parseCSVColumn(_ stmt: OpaquePointer?, column: Int32) -> Set<String> {
        guard let text = sqlite3_column_text(stmt, column) else { return [] }
        let str = String(cString: text)
        guard !str.isEmpty else { return [] }
        return Set(str.components(separatedBy: ","))
    }

    private func bindJSONSet(_ stmt: OpaquePointer?, index: Int32, set: Set<String>) {
        let data = (try? JSONEncoder().encode(set)) ?? Data("[]".utf8)
        data.withUnsafeBytes { buf in
            sqlite3_bind_text(stmt, index, buf.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(data.count), sqliteTransient)
        }
    }
}
