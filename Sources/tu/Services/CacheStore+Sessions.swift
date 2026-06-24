import Foundation
import SQLite3

extension CacheStore {
    // MARK: - Session usage read

    func sessionUsage(
        agent: Agent?,
        dateRange: (start: String, end: String)?,
        projectPath: String
    ) -> [SessionSummary] {
        queue.sync {
            var sql = Self.sessionUsageBaseSQL
            let filter = agentDateRangeFilter(agent: agent, dateRange: dateRange, alias: "pm.")
            sql += filter.fragment
            sql += " GROUP BY pm.session_id, pm.agent, pm.project_path, pm.normalized_model"

            guard let stmt = prepare(sql) else { return [] }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, projectPath, -1, sqliteTransient)
            filter.bind(to: stmt, startingAt: 2)

            let prices = PricingEngine.shared.snapshot()
            var grouped = [SessionKey: SessionPartial]()
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let row = decodeSessionRow(stmt, prices: prices) else { continue }
                let key = SessionKey(
                    sessionId: row.sessionId,
                    agent: row.agent,
                    projectPath: row.projectPath
                )
                grouped[key, default: SessionPartial()].merge(row)
            }

            return grouped
                .map { key, partial in partial.finalize(sessionId: key.sessionId) }
                .sorted { $0.startedAt > $1.startedAt }
        }
    }

    // GROUP BY includes normalized_model so each row carries a single model,
    // letting per-row cost be computed via PricingEngine before Swift merges
    // rows that share (session_id, agent, project_path) across models.
    // Qualify every column with `pm.` because the LEFT JOIN with session_meta
    // introduces an `agent` column on both sides, leaving unqualified refs
    // ambiguous. Empty-session rows excluded (synthetic bookkeeping — see
    // CacheStore.nonSyntheticSessionPredicate for the unqualified form).
    private static let sessionUsageBaseSQL = """
        SELECT pm.session_id, pm.agent, pm.project_path,
               MIN(pm.timestamp), MAX(pm.timestamp),
               pm.date,
               SUM(pm.input_tokens), SUM(pm.output_tokens),
               SUM(pm.cache_creation_tokens), SUM(pm.cache_read_tokens),
               COUNT(*),
               pm.normalized_model,
               sm.title
        FROM parsed_messages pm
        LEFT JOIN session_meta sm
               ON sm.session_id = pm.session_id AND sm.agent = pm.agent
        WHERE pm.session_id != ''
          AND pm.project_path = ?
        """

    private func decodeSessionRow(
        _ stmt: OpaquePointer?,
        prices: [String: ModelPricing]
    ) -> SessionRow? {
        guard let sessionIdPtr = sqlite3_column_text(stmt, 0),
              let agentPtr = sqlite3_column_text(stmt, 1),
              let projectPtr = sqlite3_column_text(stmt, 2),
              let datePtr = sqlite3_column_text(stmt, 5),
              let modelPtr = sqlite3_column_text(stmt, 11) else { return nil }
        let agentStr = String(cString: agentPtr)
        guard let agent = Agent(rawValue: agentStr) else { return nil }

        let titleText = sqlite3_column_text(stmt, 12).map { String(cString: $0) }
        let title = (titleText?.isEmpty ?? true) ? nil : titleText

        let normalizedModel = String(cString: modelPtr)
        let inputTokens = Int(sqlite3_column_int64(stmt, 6))
        let cacheCreationTokens = Int(sqlite3_column_int64(stmt, 8))
        let cacheReadTokens = Int(sqlite3_column_int64(stmt, 9))
        let cost = prices[normalizedModel]?.cost(
            input: inputTokens,
            output: Int(sqlite3_column_int64(stmt, 7)),
            cacheCreation: cacheCreationTokens,
            cacheRead: cacheReadTokens
        ) ?? 0

        return SessionRow(
            sessionId: String(cString: sessionIdPtr),
            agent: agent,
            projectPath: String(cString: projectPtr),
            startedAt: sqlite3_column_double(stmt, 3),
            endedAt: sqlite3_column_double(stmt, 4),
            date: String(cString: datePtr),
            inputTokens: inputTokens,
            outputTokens: Int(sqlite3_column_int64(stmt, 7)),
            cacheCreationTokens: cacheCreationTokens,
            cacheReadTokens: cacheReadTokens,
            requestCount: Int(sqlite3_column_int64(stmt, 10)),
            model: String(cString: modelPtr),
            title: title,
            cost: cost
        )
    }
}

// Per-session aggregator state. Rows are model-split; merge sums tokens /
// requests / cost, extends endedAt, and collects (model, startedAt) pairs so
// finalize() can order models by first use for the "primary model" display.
private struct SessionPartial {
    var agent: Agent = .claudeCode
    var projectPath: String = ""
    var title: String?
    var startedAt: TimeInterval = .infinity
    var endedAt: TimeInterval = 0
    var date: String = ""
    var requestCount: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cacheCreationTokens: Int = 0
    var cacheReadTokens: Int = 0
    var costUSD: Double = 0
    var models: [(model: String, startedAt: TimeInterval)] = []

    mutating func merge(_ row: SessionRow) {
        agent = row.agent
        projectPath = row.projectPath
        title = row.title
        startedAt = min(startedAt, row.startedAt)
        endedAt = max(endedAt, row.endedAt)
        date = row.date
        requestCount += row.requestCount
        inputTokens += row.inputTokens
        outputTokens += row.outputTokens
        cacheCreationTokens += row.cacheCreationTokens
        cacheReadTokens += row.cacheReadTokens
        costUSD += row.cost
        if !row.model.isEmpty {
            models.append((row.model, row.startedAt))
        }
    }

    func finalize(sessionId: String) -> SessionSummary {
        let orderedModels = models
            .sorted { $0.startedAt < $1.startedAt }
            .reduce(into: [String]()) { acc, item in
                if !acc.contains(item.model) { acc.append(item.model) }
            }
        return SessionSummary(
            sessionId: sessionId,
            agent: agent,
            projectPath: projectPath,
            title: title,
            startedAt: startedAt,
            endedAt: endedAt,
            date: date,
            requestCount: requestCount,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: cacheCreationTokens,
            cacheReadTokens: cacheReadTokens,
            costUSD: costUSD,
            models: orderedModels
        )
    }
}

private struct SessionKey: Hashable {
    let sessionId: String
    let agent: Agent
    let projectPath: String
}

private struct SessionRow {
    let sessionId: String
    let agent: Agent
    let projectPath: String
    let startedAt: TimeInterval
    let endedAt: TimeInterval
    let date: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    let requestCount: Int
    let model: String
    let title: String?
    let cost: Double
}
