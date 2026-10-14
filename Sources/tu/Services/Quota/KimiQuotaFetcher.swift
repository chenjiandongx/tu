import Foundation

final class KimiQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .kimi

    private static let endpoint = URL(string: "https://api.kimi.com/coding/v1/usages")!

    private let openCode: OpenCodeAuthStore
    private let claudeSettings: ClaudeCodeSettingsStore
    private let apiClient: APIClient

    init(
        openCode: OpenCodeAuthStore = OpenCodeAuthStore(),
        claudeSettings: ClaudeCodeSettingsStore = ClaudeCodeSettingsStore(),
        apiClient: APIClient = APIClient()
    ) {
        self.openCode = openCode
        self.claudeSettings = claudeSettings
        self.apiClient = apiClient
    }

    func fetch() async -> SubscriptionQuota {
        let keys = candidateKeys()
        guard !keys.isEmpty else {
            return Self.notFound()
        }

        for (index, key) in keys.enumerated() {
            let headers = [
                HTTPHeader.authorization: "Bearer \(key)",
                HTTPHeader.accept: "application/json"
            ]
            do {
                let (data, http) = try await apiClient.get(url: Self.endpoint, headers: headers)
                // A stale entry in an earlier source (e.g. an abandoned
                // opencode auth.json) must not mask a valid key further down.
                let hasNext = index < keys.count - 1
                if hasNext, http.statusCode == 401 || http.statusCode == 403 { continue }
                return parseResponse(data: data, status: http.statusCode)
            } catch {
                return Self.networkError(error)
            }
        }
        // Unreachable: the last candidate always returns above.
        return Self.notFound()
    }

    // opencode auth.json → Claude Code settings → process env. Deduped: the
    // same key often lives in several sources.
    private func candidateKeys() -> [String] {
        var keys: [String] = []
        if let key = openCode.key(for: OpenCodePlanID.kimi), !key.isEmpty {
            keys.append(key)
        }
        if let key = claudeSettings.kimiAPIKey() {
            keys.append(key)
        }
        let env = ProcessInfo.processInfo.environment
        for name in ["MOONSHOT_API_KEY", "KIMI_API_KEY"] {
            if let value = env[name], !value.isEmpty {
                keys.append(value)
            }
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    private func parseResponse(data: Data, status: Int) -> SubscriptionQuota {
        parseBody(data: data, status: status, authMessage: "Authentication failed (HTTP \(status))") { root in
            var tiers: [QuotaTier] = []
            let usages = root["usages"] as? [String: Any]

            // 5h window: prefer usages.limit_5h (ratio shape) — it survives the
            // fresh-window case where limits[].detail is omitted entirely.
            if let five = usages?["limit_5h"] as? [String: Any] {
                let utilization = (Self.double(five["used_ratio"]) ?? 0.0) * 100.0
                let reset = Self.isoDate(five["reset_time"] as? String)
                tiers.append(QuotaTier(name: QuotaTier.fiveHour, utilization: utilization, resetsAt: reset))
            } else if let limits = root["limits"] as? [[String: Any]] {
                // Legacy shape: limits[].detail { limit, remaining, resetTime }.
                for limitItem in limits {
                    guard let detail = limitItem["detail"] as? [String: Any] else { continue }
                    tiers.append(Self.absoluteTier(name: QuotaTier.fiveHour, detail))
                }
            }

            // Long window: usages.limit_month_total (current, monthly) or the
            // legacy top-level `usage` (weekly).
            if let month = usages?["limit_month_total"] as? [String: Any] {
                let utilization = (Self.double(month["used_ratio"]) ?? 0.0) * 100.0
                let reset = Self.isoDate(month["reset_time"] as? String)
                tiers.append(QuotaTier(name: QuotaTier.monthlyLimit, utilization: utilization, resetsAt: reset))
            } else if let usage = root["usage"] as? [String: Any] {
                tiers.append(Self.absoluteTier(name: QuotaTier.weeklyLimit, usage))
            }

            return SubscriptionQuota(
                credentialStatus: .valid,
                credentialMessage: nil,
                success: true,
                tiers: tiers,
                extraUsage: nil,
                error: nil,
                queriedAt: Date()
            )
        }
    }

    private static func absoluteTier(name: String, _ detail: [String: Any]) -> QuotaTier {
        let limit = double(detail["limit"]) ?? 1.0
        let remaining = double(detail["remaining"]) ?? 0.0
        let used = max(0.0, limit - remaining)
        let utilization = limit > 0 ? (used / limit) * 100.0 : 0.0
        let reset = isoDate(detail["resetTime"] as? String)
        return QuotaTier(name: name, utilization: utilization, resetsAt: reset)
    }

    // Quota counters arrive as decimal strings ("100"); accept JSON numbers too.
    private static func double(_ value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let string = value as? String { return Double(string) }
        return nil
    }

    // detail.resetTime carries fractional seconds (".266966Z") while
    // usages.*.reset_time has none; the default ISO8601 options reject
    // fractions, so try both. Formatters are built per call — they are not
    // Sendable, so shared statics would trip strict concurrency.
    private static func isoDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        if let date = ISO8601DateFormatter().date(from: string) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string)
    }
}
