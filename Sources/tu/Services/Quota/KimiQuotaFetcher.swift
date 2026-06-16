import Foundation

final class KimiQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .kimi

    private let openCode: OpenCodeAuthStore
    private let apiClient: APIClient

    init(openCode: OpenCodeAuthStore = OpenCodeAuthStore(), apiClient: APIClient = APIClient()) {
        self.openCode = openCode
        self.apiClient = apiClient
    }

    func fetch() async -> SubscriptionQuota {
        guard let key = APIKeyResolver.resolve(
            openCode: openCode,
            providerID: "kimi-for-coding",
            envVars: ["MOONSHOT_API_KEY", "KIMI_API_KEY"]
        ) else {
            return Self.notFound()
        }

        let url = URL(string: "https://api.kimi.com/coding/v1/usages")!
        let headers = [
            "Authorization": "Bearer \(key)",
            "Accept": "application/json"
        ]

        do {
            let (data, http) = try await apiClient.get(url: url, headers: headers)
            return parseResponse(data: data, status: http.statusCode)
        } catch {
            return Self.error(status: .valid, message: "Network error: \(error.localizedDescription)")
        }
    }

    private func parseResponse(data: Data, status: Int) -> SubscriptionQuota {
        if status == 401 || status == 403 {
            return Self.error(status: .expired, message: "Authentication failed (HTTP \(status))")
        }
        guard (200..<300).contains(status) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            return Self.error(status: .valid, message: "API error (HTTP \(status)): \(body)")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(status: .valid, message: "Failed to parse API response")
        }

        var tiers: [QuotaTier] = []
        let iso = ISO8601DateFormatter()

        // 5h window: limits[].detail { limit, remaining, resetTime }.
        if let limits = root["limits"] as? [[String: Any]] {
            for limitItem in limits {
                guard let detail = limitItem["detail"] as? [String: Any] else { continue }
                let limit = (detail["limit"] as? Double) ?? 1.0
                let remaining = (detail["remaining"] as? Double) ?? 0.0
                let used = max(0.0, limit - remaining)
                let utilization = limit > 0 ? (used / limit) * 100.0 : 0.0
                let reset = (detail["resetTime"] as? String).flatMap { iso.date(from: $0) }
                tiers.append(QuotaTier(name: QuotaTier.fiveHour, utilization: utilization, resetsAt: reset))
            }
        }

        // Weekly window: top-level `usage` { limit, remaining, resetTime }.
        if let usage = root["usage"] as? [String: Any] {
            let limit = (usage["limit"] as? Double) ?? 1.0
            let remaining = (usage["remaining"] as? Double) ?? 0.0
            let used = max(0.0, limit - remaining)
            let utilization = limit > 0 ? (used / limit) * 100.0 : 0.0
            let reset = (usage["resetTime"] as? String).flatMap { iso.date(from: $0) }
            tiers.append(QuotaTier(name: QuotaTier.weeklyLimit, utilization: utilization, resetsAt: reset))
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

    private static func notFound() -> SubscriptionQuota {
        SubscriptionQuota(
            credentialStatus: .notFound,
            credentialMessage: nil,
            success: false,
            tiers: [],
            extraUsage: nil,
            error: nil,
            queriedAt: nil
        )
    }

    private static func error(status: CredentialStatus, message: String) -> SubscriptionQuota {
        SubscriptionQuota(
            credentialStatus: status,
            credentialMessage: message,
            success: false,
            tiers: [],
            extraUsage: nil,
            error: nil,
            queriedAt: Date()
        )
    }
}
