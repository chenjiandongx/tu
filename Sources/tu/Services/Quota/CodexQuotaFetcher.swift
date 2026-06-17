import Foundation

final class CodexQuotaFetcher: QuotaFetcher {
    private static let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    let agent: QuotaAgent = .codex

    private let authPath: URL
    private let apiClient: APIClient

    init(authPath: URL? = nil, apiClient: APIClient = APIClient()) {
        self.authPath = authPath ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        self.apiClient = apiClient
    }

    func fetch() async -> SubscriptionQuota {
        guard let data = try? Data(contentsOf: authPath),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return Self.notFound()
        }

        let authMode = root["auth_mode"] as? String
        guard authMode == "chatgpt" else {
            // API-key mode has no usage API; treat as no credentials.
            return Self.notFound()
        }

        guard let tokens = root["tokens"] as? [String: Any] else {
            return Self.error(
                status: .parseError,
                message: "No tokens in Codex auth"
            )
        }

        guard let accessToken = tokens["access_token"] as? String, !accessToken.isEmpty
        else {
            return Self.error(
                status: .parseError,
                message: "access_token is empty or missing"
            )
        }

        let accountID = tokens["account_id"] as? String
        // id_token is a JWT carrying the ChatGPT plan claim; decoded locally
        // so we can label the row with the subscription tier without an extra
        // API call.
        let idToken = tokens["id_token"] as? String
        let plan = idToken.flatMap { Self.extractChatGPTPlan($0) }
        return await queryUsage(token: accessToken, accountID: accountID, plan: plan)
    }

    private static func extractChatGPTPlan(_ jwt: String) -> String? {
        guard let payload = JWT.payloadDictionary(jwt),
              let auth = payload["https://api.openai.com/auth"] as? [String: Any]
        else { return nil }
        return auth["chatgpt_plan_type"] as? String
    }

    // API is the sole source of truth for token validity. `last_refresh` age
    // is documentation about Codex CLI's auto-refresh, not actionable for tu.
    private func queryUsage(token: String, accountID: String?, plan: String?) async -> SubscriptionQuota {
        let url = Self.endpoint
        var headers: [String: String] = [
            HTTPHeader.authorization: "Bearer \(token)",
            "User-Agent": "codex-cli",
            HTTPHeader.accept: "application/json"
        ]
        if let id = accountID, !id.isEmpty {
            headers["ChatGPT-Account-Id"] = id
        }

        do {
            let (data, http) = try await apiClient.get(url: url, headers: headers)
            return parseUsageResponse(data: data, status: http.statusCode, plan: plan)
        } catch {
            return Self.error(status: .valid, message: "Network error: \(error.localizedDescription)")
        }
    }

    private func parseUsageResponse(data: Data, status: Int, plan: String?) -> SubscriptionQuota {
        if status == 401 || status == 403 {
            return Self.error(
                status: .expired,
                message: "Authentication failed (HTTP \(status)). Re-login via Codex CLI."
            )
        }
        guard (200..<300).contains(status) else {
            return Self.error(status: .valid, message: "API error (HTTP \(status))")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(status: .valid, message: "Failed to parse API response")
        }

        guard let rateLimit = root["rate_limit"] as? [String: Any] else {
            return Self.error(status: .valid, message: "Missing rate_limit in response")
        }

        var tiers: [QuotaTier] = []
        if let primary = rateLimit["primary_window"] as? [String: Any],
           let used = primary["used_percent"] as? Double {
            let name = tierName(forSeconds: primary["limit_window_seconds"] as? Int)
            let reset = (primary["reset_at"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            tiers.append(QuotaTier(name: name, utilization: used, resetsAt: reset))
        }
        if let secondary = rateLimit["secondary_window"] as? [String: Any],
           let used = secondary["used_percent"] as? Double {
            let name = tierName(forSeconds: secondary["limit_window_seconds"] as? Int)
            let reset = (secondary["reset_at"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            tiers.append(QuotaTier(name: name, utilization: used, resetsAt: reset))
        }

        return SubscriptionQuota(
            credentialStatus: .valid,
            credentialMessage: plan,
            success: true,
            tiers: tiers,
            extraUsage: nil,
            error: nil,
            queriedAt: Date()
        )
    }

    private func tierName(forSeconds seconds: Int?) -> String {
        guard let seconds else { return "unknown" }
        switch seconds {
        case CodexTierWindow.fiveHourSeconds: return QuotaTier.fiveHour
        case CodexTierWindow.sevenDaySeconds: return QuotaTier.sevenDay
        default:
            let hours = seconds / 3600
            return hours >= 24 ? "\(hours / 24)_day" : "\(hours)_hour"
        }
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
