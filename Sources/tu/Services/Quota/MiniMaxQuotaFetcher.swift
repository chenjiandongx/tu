import Foundation

final class MiniMaxQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .minimax

    private let apiClient: APIClient
    private let env: @Sendable () -> String?

    init(
        apiClient: APIClient = APIClient(),
        env: @escaping @Sendable () -> String? = { ProcessInfo.processInfo.environment["MINIMAX_API_KEY"] }
    ) {
        self.apiClient = apiClient
        self.env = env
    }

    func fetch() async -> SubscriptionQuota {
        // No OpenCode path — MiniMax API key is env-var only on the user's machine.
        guard let key = env(), !key.isEmpty else {
            return Self.notFound()
        }

        let url = URL(string: "https://api.minimaxi.com/v1/api/openplatform/coding_plan/remains")!
        let headers = [
            "Authorization": "Bearer \(key)",
            "Content-Type": "application/json"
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

        // base_resp.status_code != 0 is a business-level error.
        if let baseResp = root["base_resp"] as? [String: Any],
           let statusCode = baseResp["status_code"] as? Int,
           statusCode != 0 {
            let msg = (baseResp["status_msg"] as? String) ?? "Unknown error"
            return Self.error(status: .valid, message: "API error (code \(statusCode)): \(msg)")
        }

        // `model_remains` may be missing, explicit null, or empty array — all
        // collapse to "no data", not a parse error.
        let modelRemains = (root["model_remains"] as? [[String: Any]]) ?? []
        let general = modelRemains.first { item in
            (item["model_name"] as? String) == "general"
        }

        var tiers: [QuotaTier] = []
        if let item = general {
            // 5h tier always present.
            if let remainingPct = item["current_interval_remaining_percent"] as? Double {
                let reset = (item["end_time"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
                tiers.append(QuotaTier(
                    name: QuotaTier.fiveHour,
                    utilization: 100.0 - remainingPct,
                    resetsAt: reset
                ))
            }
            // Weekly tier only when status == 1 (status 3 = no weekly quota; other values = unknown).
            if (item["current_weekly_status"] as? Int) == 1,
               let weeklyRemaining = item["current_weekly_remaining_percent"] as? Double {
                let reset = (item["weekly_end_time"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
                tiers.append(QuotaTier(
                    name: QuotaTier.weeklyLimit,
                    utilization: 100.0 - weeklyRemaining,
                    resetsAt: reset
                ))
            }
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
