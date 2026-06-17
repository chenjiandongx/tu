import Foundation
import SQLite3

extension CacheStore {
    func rebuildAggregates(agent: Agent) {
        guard db != nil else { return }
        if let delStmt = prepare("DELETE FROM daily_usage WHERE agent = ?") {
            defer { sqlite3_finalize(delStmt) }
            sqlite3_bind_text(delStmt, 1, agent.rawValue, -1, sqliteTransient)
            sqlite3_step(delStmt)
        }

        var activeHoursMap = [String: Int]()
        let activeSQL = """
            SELECT date, COUNT(DISTINCT hour) as active_hours
            FROM parsed_messages
            -- Exclude empty-session rows: Claude Code synthetic bookkeeping, not real activity.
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

        computeCosts(
            agent: agent,
            groupBy: "date",
            extraWhere: "",
            updateTable: "daily_usage",
            updateColumn: "date"
        )
    }

    private func computeCosts(agent: Agent, groupBy: String, extraWhere: String, updateTable: String, updateColumn: String) {
        let sql = """
            SELECT \(groupBy), normalized_model,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages WHERE agent = ? AND normalized_model != ''\(extraWhere)
            GROUP BY \(groupBy), normalized_model
            """
        guard let stmt = prepare(sql) else { return }
        sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)

        var costs = [String: Double]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let group = String(cString: sqlite3_column_text(stmt, 0))
            let normalizedModel = String(cString: sqlite3_column_text(stmt, 1))
            let input = Int(sqlite3_column_int64(stmt, 2))
            let output = Int(sqlite3_column_int64(stmt, 3))
            let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
            let cacheRead = Int(sqlite3_column_int64(stmt, 5))
            let cost = PricingEngine.shared.cost(
                input: input, output: output,
                cacheCreation: cacheCreate, cacheRead: cacheRead,
                model: normalizedModel
            )
            costs[group, default: 0] += cost
        }
        sqlite3_finalize(stmt)

        let updateSQL = "UPDATE \(updateTable) SET cost_usd = ? WHERE \(updateColumn) = ? AND agent = ?"
        guard let updateStmt = prepare(updateSQL) else { return }
        defer { sqlite3_finalize(updateStmt) }
        for (group, cost) in costs {
            sqlite3_bind_double(updateStmt, 1, cost)
            sqlite3_bind_text(updateStmt, 2, group, -1, sqliteTransient)
            sqlite3_bind_text(updateStmt, 3, agent.rawValue, -1, sqliteTransient)
            sqlite3_step(updateStmt)
            sqlite3_reset(updateStmt)
        }
    }
}
