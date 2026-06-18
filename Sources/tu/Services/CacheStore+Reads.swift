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

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let row = decodeDailyAgentRow(stmt) else { continue }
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

        while sqlite3_step(stmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(stmt, 0))
            let inputTokens = Int(sqlite3_column_int64(stmt, 1))
            let outputTokens = Int(sqlite3_column_int64(stmt, 2))
            let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 3))
            let cacheReadTokens = Int(sqlite3_column_int64(stmt, 4))
            let requestCount = Int(sqlite3_column_int64(stmt, 5))
            let sessionCount = Int(sqlite3_column_int64(stmt, 6))
            let activeHours = Int(sqlite3_column_int64(stmt, 7))
            let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 8)).utf8))) ?? []
            let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 9)).utf8))) ?? []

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
        _ stmt: OpaquePointer?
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
        let models: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 9)).utf8))) ?? []
        let projects: Set<String> = (try? JSONDecoder().decode(Set<String>.self, from: Data(String(cString: sqlite3_column_text(stmt, 10)).utf8))) ?? []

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
            -- Empty session_id = Claude Code synthetic bookkeeping, not real activity (mirrors rebuildAggregates).
            FROM parsed_messages WHERE session_id != ''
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
            // Empty-session filter in GROUP_CONCAT mirrors rebuildAggregates / fetchUnionActiveHours.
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
            if let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange) {
                sql += filter
            }
            sql += " GROUP BY project_path, normalized_model"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            bindAgentOptionalDateRange(stmt, agent: agent, dateRange: dateRange)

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
            if let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange) {
                sql += filter
            }
            sql += " GROUP BY normalized_model ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            bindAgentOptionalDateRange(stmt, agent: agent, dateRange: dateRange)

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

    // MARK: - Receipt (per agent, scoped by optional date range)

    func receiptData(agent: Agent?, dateRange: (start: String, end: String)?) -> UsageReceipt? {
        queue.sync {
            guard self.db != nil else { return nil }
            let agentFilter = agent.map { _ in "AND agent = ?" } ?? ""
            let dateFilter = dateRange.map { _ in "AND date >= ? AND date <= ?" } ?? ""
            let sql = """
                SELECT agent, normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages
                WHERE normalized_model != '' \(agentFilter) \(dateFilter)
                GROUP BY agent, normalized_model
                ORDER BY agent, SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC
                """
            guard let stmt = prepare(sql) else { return nil }
            defer { sqlite3_finalize(stmt) }
            var bindIdx: Int32 = 1
            if let agent {
                sqlite3_bind_text(stmt, bindIdx, agent.rawValue, -1, sqliteTransient)
                bindIdx += 1
            }
            if let dateRange {
                sqlite3_bind_text(stmt, bindIdx, dateRange.start, -1, sqliteTransient)
                bindIdx += 1
                sqlite3_bind_text(stmt, bindIdx, dateRange.end, -1, sqliteTransient)
                bindIdx += 1
            }

            let prices = PricingEngine.shared.snapshot()
            struct Accumulator {
                var models: [(name: String, tokens: Int)] = []
                var input = 0, output = 0, cache = 0, requests = 0
                var inputCost: Double = 0, outputCost: Double = 0, cacheCost: Double = 0
            }
            var byAgent: [Agent: Accumulator] = [:]
            var anyRows = false
            while sqlite3_step(stmt) == SQLITE_ROW {
                anyRows = true
                let agentStr = String(cString: sqlite3_column_text(stmt, 0))
                guard let agentValue = Agent(rawValue: agentStr) else { continue }
                let model = String(cString: sqlite3_column_text(stmt, 1))
                let input = Int(sqlite3_column_int64(stmt, 2))
                let output = Int(sqlite3_column_int64(stmt, 3))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
                let cacheRead = Int(sqlite3_column_int64(stmt, 5))
                let reqs = Int(sqlite3_column_int64(stmt, 6))

                var acc = byAgent[agentValue] ?? Accumulator()
                acc.models.append((name: ModelUsage.friendlyName(model), tokens: input + output + cacheCreate + cacheRead))
                acc.input += input
                acc.output += output
                acc.cache += cacheCreate + cacheRead
                acc.requests += reqs
                if let p = prices[model] {
                    acc.inputCost += Double(input) * p.input
                    acc.outputCost += Double(output) * p.output
                    acc.cacheCost += Double(cacheCreate) * p.cacheCreation + Double(cacheRead) * p.cacheRead
                }
                byAgent[agentValue] = acc
            }
            guard anyRows else { return nil }

            var streakClauses: [String] = []
            if agent != nil { streakClauses.append("agent = ?") }
            if dateRange != nil { streakClauses.append("date >= ?") }
            if dateRange != nil { streakClauses.append("date <= ?") }
            let streakWhere = streakClauses.isEmpty ? "" : "WHERE \(streakClauses.joined(separator: " AND "))"
            let streakSQL = "SELECT DISTINCT date FROM parsed_messages \(streakWhere)"
            guard let streakStmt = prepare(streakSQL) else { return nil }
            defer { sqlite3_finalize(streakStmt) }
            var streakBindIdx: Int32 = 1
            if let agent {
                sqlite3_bind_text(streakStmt, streakBindIdx, agent.rawValue, -1, sqliteTransient)
                streakBindIdx += 1
            }
            if let dateRange {
                sqlite3_bind_text(streakStmt, streakBindIdx, dateRange.start, -1, sqliteTransient)
                streakBindIdx += 1
                sqlite3_bind_text(streakStmt, streakBindIdx, dateRange.end, -1, sqliteTransient)
                streakBindIdx += 1
            }
            var activeDates = Set<String>()
            while sqlite3_step(streakStmt) == SQLITE_ROW {
                activeDates.insert(String(cString: sqlite3_column_text(streakStmt, 0)))
            }

            let longest = Self.receiptLongestStreak(activeDates)
            let current = Self.receiptCurrentStreak(activeDates, today: Self.receiptToday())

            let entries = byAgent.keys.sorted(by: { $0.rawValue < $1.rawValue }).map { agentKey -> UsageReceipt.AgentEntry in
                let acc = byAgent[agentKey]!
                return UsageReceipt.AgentEntry(
                    agent: agentKey,
                    models: acc.models.sorted(by: { $0.tokens > $1.tokens })
                        .map { UsageReceipt.ModelLine(modelName: $0.name, totalTokens: $0.tokens) },
                    inputTokens: acc.input,
                    outputTokens: acc.output,
                    cacheTokens: acc.cache,
                    totalTokens: acc.input + acc.output + acc.cache,
                    inputCost: acc.inputCost,
                    outputCost: acc.outputCost,
                    cacheCost: acc.cacheCost,
                    requests: acc.requests
                )
            }

            return UsageReceipt(
                generatedAt: Date.now,
                entries: entries,
                activeDays: activeDates.count,
                totalRequests: entries.reduce(0) { $0 + $1.requests },
                longestStreak: longest,
                currentStreak: current
            )
        }
    }

    // MARK: - Receipt streak helpers (prototype-only duplication; plan extracts to StreakCalculator)
    private static let receiptFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
    private static let receiptCalendar = Calendar(identifier: .gregorian)

    private static func receiptToday() -> String {
        receiptFormatter.string(from: Date.now)
    }

    private static func receiptLongestStreak(_ active: Set<String>) -> Int {
        guard !active.isEmpty else { return 0 }
        let sorted = active.sorted()
        var longest = 0, current = 0
        var previous: String?
        for date in sorted {
            if let prev = previous, receiptDaysBetween(prev, date) == 1 {
                current += 1
            } else {
                current = 1
            }
            longest = max(longest, current)
            previous = date
        }
        return longest
    }

    private static func receiptCurrentStreak(_ active: Set<String>, today: String) -> Int {
        var streak = 0
        var cursor = today
        while active.contains(cursor) {
            streak += 1
            guard let next = receiptAddDays(cursor, -1) else { break }
            cursor = next
        }
        return streak
    }

    private static func receiptAddDays(_ date: String, _ amount: Int) -> String? {
        var comps = DateComponents()
        comps.year = Int(date.prefix(4))
        comps.month = Int(date.dropFirst(5).prefix(2))
        comps.day = Int(date.suffix(2))
        guard let d = receiptCalendar.date(from: comps),
              let result = receiptCalendar.date(byAdding: .day, value: amount, to: d) else { return nil }
        return receiptFormatter.string(from: result)
    }

    private static func receiptDaysBetween(_ start: String, _ end: String) -> Int {
        guard let s = receiptFormatter.date(from: start),
              let e = receiptFormatter.date(from: end) else { return 0 }
        return receiptCalendar.dateComponents([.day], from: s, to: e).day ?? 0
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
