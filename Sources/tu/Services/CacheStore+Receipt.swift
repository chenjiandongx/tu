import Foundation
import SQLite3

extension CacheStore {
    // MARK: - Receipt read

    func receiptData(dateRange: (start: String, end: String)?, models: Set<String>?) -> UsageReceipt? {
        queue.sync {
            guard self.db != nil else { return nil }
            var sql = """
                SELECT normalized_model,
                       SUM(input_tokens), SUM(output_tokens),
                       SUM(cache_creation_tokens), SUM(cache_read_tokens),
                       COUNT(*)
                FROM parsed_messages
                WHERE normalized_model != ''
                """
            if let f = agentDateRangeFilter(agent: nil, dateRange: dateRange) { sql += f }
            let modelFilter: String = {
                guard let models, !models.isEmpty else { return "" }
                let placeholders = Array(repeating: "?", count: models.count).joined(separator: ", ")
                return " AND normalized_model IN (\(placeholders))"
            }()
            sql += modelFilter + " GROUP BY normalized_model ORDER BY SUM(input_tokens + output_tokens + cache_creation_tokens + cache_read_tokens) DESC"
            guard let stmt = prepare(sql) else { return nil }
            defer { sqlite3_finalize(stmt) }
            // Bind order: date range first (matches agentDateRangeFilter), then IN placeholders.
            var bindIdx: Int32 = 1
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
            var lines: [(normalized: String, friendly: String, tokens: Int)] = []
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

                lines.append((normalized: model, friendly: ModelUsage.friendlyName(model), tokens: input + output + cacheCreate + cacheRead))
                inputTokens += input
                outputTokens += output
                cacheTokens += cacheCreate + cacheRead
                requests += reqs
                if let p = prices[model] {
                    inputCost += p.inputCost(input)
                    outputCost += p.outputCost(output)
                    cacheCost += p.cacheCost(creation: cacheCreate, read: cacheRead)
                }
            }
            guard anyRows else { return nil }

            return UsageReceipt(
                generatedAt: Date.now,
                dateRange: dateRange.map { UsageReceipt.DateRange(start: $0.start, end: $0.end) },
                models: lines.map {
                    UsageReceipt.ModelLine(modelName: $0.friendly, normalizedModel: $0.normalized, totalTokens: $0.tokens)
                },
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
