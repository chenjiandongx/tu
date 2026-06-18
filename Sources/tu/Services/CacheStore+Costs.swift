import Foundation
import SQLite3

// Cost computation lives separately from row reads so price refreshes have a
// single, narrow code path: recompute perAgentDayCost → stamp into existing
// rows. Nothing in here writes daily_usage.
extension CacheStore {
    // One scan of parsed_messages → per-(date, agent) cost. Bounded by N days ×
    // M models. Callers should cache and invalidate on price refresh or token
    // change.
    func perAgentDayCost(agent: Agent?) -> [String: [Agent: Double]] {
        queue.sync { readPerAgentDayCost(agent: agent) }
    }

    // Merge per-(date, agent) costs into rows. For the .all filter (singleAgent
    // = nil) stamps each perAgentBreakdown entry and sums to total; otherwise
    // stamps the single agent's cost as daily.costUSD.
    internal func stampCosts(
        into rows: inout [String: DailyUsage],
        costs: [String: [Agent: Double]],
        singleAgent: Agent?
    ) {
        for (date, agentCosts) in costs {
            guard var daily = rows[date] else { continue }
            if let singleAgent {
                daily.costUSD = agentCosts[singleAgent] ?? 0
            } else {
                for (agent, var breakdown) in daily.perAgentBreakdown {
                    breakdown.costUSD = agentCosts[agent] ?? 0
                    daily.perAgentBreakdown[agent] = breakdown
                    daily.costUSD += breakdown.costUSD
                }
            }
            rows[date] = daily
        }
    }

    // Caller must hold `queue`.
    internal func readPerAgentDayCost(agent: Agent?) -> [String: [Agent: Double]] {
        if let agent {
            return readPerAgentDayCost(filteredAgent: agent)
        }
        return readPerAgentDayCostAllAgents()
    }

    private func readPerAgentDayCost(filteredAgent: Agent) -> [String: [Agent: Double]] {
        let sql = """
            SELECT date, normalized_model,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages
            WHERE agent = ? AND normalized_model != ''
            GROUP BY date, normalized_model
            """
        guard let stmt = prepare(sql) else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, filteredAgent.rawValue, -1, sqliteTransient)

        // model column is normalized_model, already normalized — skip per-row
        // lock + normalize inside the loop.
        let prices = PricingEngine.shared.snapshot()
        var result = [String: [Agent: Double]]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(stmt, 0))
            let model = String(cString: sqlite3_column_text(stmt, 1))
            guard let p = prices[model] else { continue }
            let input = Int(sqlite3_column_int64(stmt, 2))
            let output = Int(sqlite3_column_int64(stmt, 3))
            let cacheCreate = Int(sqlite3_column_int64(stmt, 4))
            let cacheRead = Int(sqlite3_column_int64(stmt, 5))
            result[date, default: [:]][filteredAgent, default: 0] += p.cost(
                input: input, output: output,
                cacheCreation: cacheCreate, cacheRead: cacheRead
            )
        }
        return result
    }

    private func readPerAgentDayCostAllAgents() -> [String: [Agent: Double]] {
        let sql = """
            SELECT date, agent, normalized_model,
                   SUM(input_tokens), SUM(output_tokens),
                   SUM(cache_creation_tokens), SUM(cache_read_tokens)
            FROM parsed_messages
            WHERE normalized_model != ''
            GROUP BY date, agent, normalized_model
            """
        guard let stmt = prepare(sql) else { return [:] }
        defer { sqlite3_finalize(stmt) }

        let prices = PricingEngine.shared.snapshot()
        var result = [String: [Agent: Double]]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let date = String(cString: sqlite3_column_text(stmt, 0))
            let agentStr = String(cString: sqlite3_column_text(stmt, 1))
            guard let agentValue = Agent(rawValue: agentStr) else { continue }
            let model = String(cString: sqlite3_column_text(stmt, 2))
            guard let p = prices[model] else { continue }
            let input = Int(sqlite3_column_int64(stmt, 3))
            let output = Int(sqlite3_column_int64(stmt, 4))
            let cacheCreate = Int(sqlite3_column_int64(stmt, 5))
            let cacheRead = Int(sqlite3_column_int64(stmt, 6))
            result[date, default: [:]][agentValue, default: 0] += p.cost(
                input: input, output: output,
                cacheCreation: cacheCreate, cacheRead: cacheRead
            )
        }
        return result
    }
}
