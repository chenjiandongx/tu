import Foundation
import SQLite3

extension CacheStore {
    // MARK: - Daily usage read

    func dailyUsageWithBreakdown() -> [String: DailyUsage] {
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

            // UNION across agents: per-agent rows would double-count overlapping work windows.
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

    func dailyUsage(agent: Agent) -> [String: DailyUsage] {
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

    // MARK: - Project usage read

    func projectUsage(agent: Agent?, dateRange: (start: String, end: String)?) -> [ProjectUsage] {
        queue.sync {
            guard let db else { return [] }

            // Group by (project_path, normalized_model) so cost can be computed per row
            // via PricingEngine, then aggregated per project in Swift.
            var sql = """
                SELECT project_path,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*),
                       GROUP_CONCAT(DISTINCT CASE WHEN session_id != '' THEN session_id END),
                       normalized_model
                FROM parsed_messages
                WHERE project_path != ''
                """
            if agent != nil { sql += " AND agent = ?" }
            if dateRange != nil { sql += " AND date >= ? AND date <= ?" }
            sql += " GROUP BY project_path, normalized_model"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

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

            var grouped = [String: ProjectUsage]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheReadTokens = Int(sqlite3_column_int64(stmt, 4))
                let requestCount = Int(sqlite3_column_int64(stmt, 5))
                let sessions = parseCSVColumn(stmt, column: 6)
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 7))
                let cost = PricingEngine.shared.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreationTokens, cacheRead: cacheReadTokens,
                    model: normalizedModel
                )

                if var existing = grouped[path] {
                    existing.inputTokens += inputTokens
                    existing.outputTokens += outputTokens
                    existing.cacheCreationTokens += cacheCreationTokens
                    existing.cacheReadTokens += cacheReadTokens
                    existing.totalTokens += inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
                    existing.requestCount += requestCount
                    existing.costUSD += cost
                    existing.sessions.formUnion(sessions)
                    existing.sessionCount = existing.sessions.count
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
                        sessionCount: sessions.count,
                        sessions: sessions,
                        costUSD: cost
                    )
                }
            }

            return grouped.values.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    // MARK: - Model usage read

    func modelUsage(agent: Agent?, dateRange: (start: String, end: String)?) -> [ModelUsage] {
        queue.sync {
            guard let db else { return [] }

            var sql = """
                SELECT normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens)
                FROM parsed_messages WHERE model != ''
                """
            if agent != nil { sql += " AND agent = ?" }
            if dateRange != nil { sql += " AND date >= ? AND date <= ?" }
            sql += " GROUP BY normalized_model ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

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

            var result = [ModelUsage]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 3))
                let cacheRead = Int(sqlite3_column_int64(stmt, 4))
                let cost = PricingEngine.shared.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreate, cacheRead: cacheRead,
                    model: normalizedModel
                )
                result.append(ModelUsage(
                    model: normalizedModel,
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

    func hourlyUsage(date: String, agent: Agent?) -> [HourlyUsage] {
        queue.sync {
            guard let db else { return [] }

            let sql: String
            if agent != nil {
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
}
