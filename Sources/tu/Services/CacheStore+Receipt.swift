import Foundation
import SQLite3

extension CacheStore {
    // MARK: - Receipt read

    func receiptData(agent: Agent?, dateRange: (start: String, end: String)?, models: Set<String>?) -> UsageReceipt? {
        queue.sync {
            guard self.db != nil else { return nil }
            let agentFilter = agent.map { _ in "AND agent = ?" } ?? ""
            let dateFilter = dateRange.map { _ in "AND date >= ? AND date <= ?" } ?? ""
            let modelFilter: String = {
                guard let models, !models.isEmpty else { return "" }
                let placeholders = Array(repeating: "?", count: models.count).joined(separator: ", ")
                return "AND normalized_model IN (\(placeholders))"
            }()
            let sql = """
                SELECT normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages
                WHERE normalized_model != '' \(agentFilter) \(dateFilter) \(modelFilter)
                GROUP BY normalized_model
                ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC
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
            if let models, !models.isEmpty {
                for m in models {
                    sqlite3_bind_text(stmt, bindIdx, m, -1, sqliteTransient)
                    bindIdx += 1
                }
            }

            let prices = PricingEngine.shared.snapshot()
            var lines: [(name: String, tokens: Int)] = []
            var inputTokens = 0, outputTokens = 0, cacheTokens = 0, requests = 0
            var inputCost: Double = 0, outputCost: Double = 0, cacheCost: Double = 0
            var anyRows = false
            while sqlite3_step(stmt) == SQLITE_ROW {
                anyRows = true
                let model = String(cString: sqlite3_column_text(stmt, 0))
                let input = Int(sqlite3_column_int64(stmt, 1))
                let output = Int(sqlite3_column_int64(stmt, 2))
                let cacheCreate = Int(sqlite3_column_int64(stmt, 3))
                let cacheRead = Int(sqlite3_column_int64(stmt, 4))
                let reqs = Int(sqlite3_column_int64(stmt, 5))

                lines.append((name: ModelUsage.friendlyName(model), tokens: input + output + cacheCreate + cacheRead))
                inputTokens += input
                outputTokens += output
                cacheTokens += cacheCreate + cacheRead
                requests += reqs
                if let p = prices[model] {
                    inputCost += Double(input) * p.input
                    outputCost += Double(output) * p.output
                    cacheCost += Double(cacheCreate) * p.cacheCreation + Double(cacheRead) * p.cacheRead
                }
            }
            guard anyRows else { return nil }

            return UsageReceipt(
                generatedAt: Date.now,
                models: lines.map { UsageReceipt.ModelLine(modelName: $0.name, totalTokens: $0.tokens) },
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheTokens: cacheTokens,
                totalTokens: inputTokens + outputTokens + cacheTokens,
                inputCost: inputCost,
                outputCost: outputCost,
                cacheCost: cacheCost,
                totalRequests: requests
            )
        }
    }
}
