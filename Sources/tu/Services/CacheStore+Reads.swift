import Foundation
import SQLite3

extension CacheStore {
    // MARK: - Daily usage read

    // Convenience: rows + cost combined. Use the split API below when caching
    // rows and costs separately, so a price refresh can invalidate only costs.
    func dailyUsageWithBreakdown() -> [String: DailyUsage] {
        queue.sync {
            var rows = readDailyRowsAllAgents()
            let costs = readPerAgentDayCost(agent: nil)
            stampCosts(into: &rows, costs: costs, singleAgent: nil)
            return rows
        }
    }

    func dailyUsage(agent: Agent) -> [String: DailyUsage] {
        queue.sync {
            var rows = readDailyRowsSingleAgent(agent: agent)
            let costs = readPerAgentDayCost(agent: agent)
            stampCosts(into: &rows, costs: costs, singleAgent: agent)
            return rows
        }
    }

    // MARK: - Split API

    func dailyUsageRowsWithBreakdown() -> [String: DailyUsage] {
        queue.sync { readDailyRowsAllAgents() }
    }

    func dailyUsageRows(agent: Agent) -> [String: DailyUsage] {
        queue.sync { readDailyRowsSingleAgent(agent: agent) }
    }

    // MARK: - Row readers (caller must hold `queue`)

    private func readDailyRowsAllAgents() -> [String: DailyUsage] {
        guard let db else { return [:] }
        var result = [String: DailyUsage]()

        var stmt: OpaquePointer?
        let sql = """
            SELECT date, agent, input_tokens, output_tokens, cache_creation_tokens,
                   cache_read_tokens, request_count, session_count, active_hours,
                   models_json, projects_json
            FROM daily_usage ORDER BY date
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }

        let decoder = JSONDecoder()
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let row = decodeDailyAgentRow(stmt, decoder: decoder) else { continue }
            if var existing = result[row.date] {
                existing.inputTokens += row.usage.inputTokens
                existing.outputTokens += row.usage.outputTokens
                existing.cacheCreationTokens += row.usage.cacheCreationTokens
                existing.cacheReadTokens += row.usage.cacheReadTokens
                existing.totalTokens += row.usage.totalTokens
                existing.sessionCount += row.usage.sessionCount
                existing.requestCount += row.usage.requestCount
                existing.models.formUnion(row.models)
                existing.projects.formUnion(row.projects)
                existing.perAgentBreakdown[row.agent] = row.usage
                result[row.date] = existing
            } else {
                result[row.date] = DailyUsage(
                    date: row.date,
                    inputTokens: row.usage.inputTokens,
                    outputTokens: row.usage.outputTokens,
                    cacheCreationTokens: row.usage.cacheCreationTokens,
                    cacheReadTokens: row.usage.cacheReadTokens,
                    totalTokens: row.usage.totalTokens,
                    sessionCount: row.usage.sessionCount,
                    requestCount: row.usage.requestCount,
                    activeHours: 0,
                    sessions: [],
                    models: row.models,
                    projects: row.projects,
                    perAgentBreakdown: [row.agent: row.usage],
                    costUSD: 0
                )
            }
        }

        let unionActiveHours = fetchUnionActiveHours(db)
        for (date, _) in result {
            result[date]?.activeHours = unionActiveHours[date] ?? 0
        }

        return result
    }

    private func readDailyRowsSingleAgent(agent: Agent) -> [String: DailyUsage] {
        guard let db else { return [:] }
        var result = [String: DailyUsage]()

        var stmt: OpaquePointer?
        let sql = """
            SELECT date, input_tokens, output_tokens, cache_creation_tokens,
                   cache_read_tokens, request_count, session_count, active_hours,
                   models_json, projects_json
            FROM daily_usage WHERE agent = ? ORDER BY date
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, agent.rawValue, -1, sqliteTransient)

        let decoder = JSONDecoder()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(stmt, 0))
            let inputTokens = Int(sqlite3_column_int64(stmt, 1))
            let outputTokens = Int(sqlite3_column_int64(stmt, 2))
            let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 3))
            let cacheReadTokens = Int(sqlite3_column_int64(stmt, 4))
            let requestCount = Int(sqlite3_column_int64(stmt, 5))
            let sessionCount = Int(sqlite3_column_int64(stmt, 6))
            let activeHours = Int(sqlite3_column_int64(stmt, 7))
            let models: Set<String> = (try? decoder.decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 8)).utf8))) ?? []
            let projects: Set<String> = (try? decoder.decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 9)).utf8))) ?? []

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
                costUSD: 0
            )
        }

        return result
    }

    // Unknown agent strings return nil so callers can `continue` without a type-check branch.
    private func decodeDailyAgentRow(
        _ stmt: OpaquePointer?,
        decoder: JSONDecoder
    ) -> (date: String, agent: Agent, usage: DailyUsage.AgentDayUsage, models: Set<String>, projects: Set<String>)? {
        let agentStr = String(cString: sqlite3_column_text(stmt, 1))
        guard let agent = Agent(rawValue: agentStr) else { return nil }

        let date = String(cString: sqlite3_column_text(stmt, 0))
        let inputTokens = Int(sqlite3_column_int64(stmt, 2))
        let outputTokens = Int(sqlite3_column_int64(stmt, 3))
        let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 4))
        let cacheReadTokens = Int(sqlite3_column_int64(stmt, 5))
        let requestCount = Int(sqlite3_column_int64(stmt, 6))
        let sessionCount = Int(sqlite3_column_int64(stmt, 7))
        let activeHours = Int(sqlite3_column_int64(stmt, 8))
        let models: Set<String> = (try? decoder.decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 9)).utf8))) ?? []
        let projects: Set<String> = (try? decoder.decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 10)).utf8))) ?? []

        let usage = DailyUsage.AgentDayUsage(
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: cacheCreationTokens,
            cacheReadTokens: cacheReadTokens,
            totalTokens: inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens,
            sessionCount: sessionCount,
            requestCount: requestCount,
            activeHours: activeHours,
            models: models,
            costUSD: 0
        )
        return (date, agent, usage, models, projects)
    }

    // UNION across agents: per-agent rows would double-count overlapping work windows.
    private func fetchUnionActiveHours(_ db: OpaquePointer?) -> [String: Int] {
        var unionActiveHours = [String: Int]()
        let unionSQL = """
            SELECT date, COUNT(DISTINCT hour) as active_hours
            FROM parsed_messages WHERE \(Self.nonSyntheticSessionPredicate)
            GROUP BY date
            """
        guard let unionStmt = prepare(unionSQL) else { return unionActiveHours }
        while sqlite3_step(unionStmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(unionStmt, 0))
            unionActiveHours[date] = Int(sqlite3_column_int64(unionStmt, 1))
        }
        sqlite3_finalize(unionStmt)
        return unionActiveHours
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
                       GROUP_CONCAT(DISTINCT CASE WHEN \(Self.nonSyntheticSessionPredicate) THEN session_id END),
                       normalized_model
                FROM parsed_messages
                WHERE project_path != ''
                """
            let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange)
            sql += filter.fragment
            sql += " GROUP BY project_path, normalized_model"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            filter.bind(to: stmt)

            let prices = PricingEngine.shared.snapshot()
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
                let cost = prices[normalizedModel]?.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreationTokens, cacheRead: cacheReadTokens
                ) ?? 0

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
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages WHERE normalized_model != ''
                """
            let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange)
            sql += filter.fragment
            sql += " GROUP BY normalized_model ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            filter.bind(to: stmt)

            let prices = PricingEngine.shared.snapshot()
            var result = [ModelUsage]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 0))
                let inputTokens = Int(sqlite3_column_int64(stmt, 1))
                let outputTokens = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 3))
                let cacheRead = Int(sqlite3_column_int64(stmt, 4))
                let requestCount = Int(sqlite3_column_int64(stmt, 5))
                let price = prices[normalizedModel]
                let cost = price?.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreate, cacheRead: cacheRead
                ) ?? 0
                result.append(ModelUsage(
                    model: normalizedModel,
                    totalTokens: inputTokens + outputTokens + cacheCreate + cacheRead,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreate,
                    cacheReadTokens: cacheRead,
                    costUSD: cost,
                    isPriced: price != nil,
                    requestCount: requestCount
                ))
            }
            return result
        }
    }

    func modelUsageByAgent(date: String, agent: Agent?) -> [Agent: [ModelUsage]] {
        queue.sync {
            guard let db else { return [:] }

            var sql = """
                SELECT agent, normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages WHERE normalized_model != ''
                """
            let filter = agentDateRangeFilter(agent: agent, dateRange: (start: date, end: date))
            sql += filter.fragment
            sql += """
                 GROUP BY agent, normalized_model
                 ORDER BY agent, SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC
                """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }

            filter.bind(to: stmt)

            let prices = PricingEngine.shared.snapshot()
            var result: [Agent: [ModelUsage]] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                let agentName = String(cString: sqlite3_column_text(stmt, 0))
                guard let rowAgent = Agent(rawValue: agentName) else { continue }
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 1))
                let inputTokens = Int(sqlite3_column_int64(stmt, 2))
                let outputTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
                let cacheRead = Int(sqlite3_column_int64(stmt, 5))
                let requestCount = Int(sqlite3_column_int64(stmt, 6))
                let price = prices[normalizedModel]
                let cost = price?.cost(
                    input: inputTokens, output: outputTokens,
                    cacheCreation: cacheCreate, cacheRead: cacheRead
                ) ?? 0
                result[rowAgent, default: []].append(ModelUsage(
                    model: normalizedModel,
                    totalTokens: inputTokens + outputTokens + cacheCreate + cacheRead,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreate,
                    cacheReadTokens: cacheRead,
                    costUSD: cost,
                    isPriced: price != nil,
                    requestCount: requestCount
                ))
            }
            return result
        }
    }

    // MARK: - Model daily trend read

    /// Per-(date, model) aggregates for the Model tab trend chart. Sparse —
    /// only dates with rows appear; callers densify against their own axis.
    func modelDailyUsage(agent: Agent?, dateRange: (start: String, end: String)?) -> [String: [ModelUsage]] {
        queue.sync {
            guard let db else { return [:] }

            var sql = """
                SELECT date, normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages WHERE normalized_model != ''
                """
            let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange)
            sql += filter.fragment
            sql += """
                 GROUP BY date, normalized_model
                 ORDER BY date, SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC
                """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }

            filter.bind(to: stmt)

            let prices = PricingEngine.shared.snapshot()
            var result = [String: [ModelUsage]]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let date = String(cString: sqlite3_column_text(stmt, 0))
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 1))
                let inputTokens = Int(sqlite3_column_int64(stmt, 2))
                let outputTokens = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
                let cacheRead = Int(sqlite3_column_int64(stmt, 5))
                let requestCount = Int(sqlite3_column_int64(stmt, 6))
                let price = prices[normalizedModel]
                result[date, default: []].append(ModelUsage(
                    model: normalizedModel,
                    totalTokens: inputTokens + outputTokens + cacheCreate + cacheRead,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheCreationTokens: cacheCreate,
                    cacheReadTokens: cacheRead,
                    costUSD: price?.cost(
                        input: inputTokens, output: outputTokens,
                        cacheCreation: cacheCreate, cacheRead: cacheRead
                    ) ?? 0,
                    isPriced: price != nil,
                    requestCount: requestCount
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

            let prices = PricingEngine.shared.snapshot()
            var hourlyMap = [Int: (input: Int, output: Int, cacheCreate: Int, cacheRead: Int, requests: Int, cost: Double)]()

            while sqlite3_step(stmt) == SQLITE_ROW {
                let hour = Int(sqlite3_column_int64(stmt, 0))
                let normalizedModel = String(cString: sqlite3_column_text(stmt, 1))
                let input = Int(sqlite3_column_int64(stmt, 2))
                let output = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
                let cacheRead = Int(sqlite3_column_int64(stmt, 5))
                let requests = Int(sqlite3_column_int64(stmt, 6))
                let cost = prices[normalizedModel]?.cost(
                    input: input, output: output,
                    cacheCreation: cacheCreate, cacheRead: cacheRead
                ) ?? 0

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
