import Foundation

final class GLMQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .glm

    private let openCode: OpenCodeAuthStore
    private let apiClient: APIClient

    init(openCode: OpenCodeAuthStore = OpenCodeAuthStore(), apiClient: APIClient = APIClient()) {
        self.openCode = openCode
        self.apiClient = apiClient
    }

    func fetch() async -> SubscriptionQuota {
        guard let key = APIKeyResolver.resolve(
            openCode: openCode,
            providerID: OpenCodePlanID.glm,
            envVars: ["ZHIPU_API_KEY", "ZAI_API_KEY"]
        ) else {
            return Self.notFound()
        }
        return await queryBothHosts(key: key)
    }

    // Try api.z.ai first, then open.bigmodel.cn on auth/server/network errors.
    // Same path and JSON shape on both. Fallback NOT triggered on 429 (same
    // account, same rate limit) or non-auth `success: false` (e.g. service
    // outage).
    private func queryBothHosts(key: String) async -> SubscriptionQuota {
        let hosts = [
            "https://api.z.ai",
            "https://open.bigmodel.cn"
        ]
        // Priority: auth (1) > server (2) > network (3). Lowest wins.
        func priority(_ q: SubscriptionQuota) -> Int {
            if q.credentialStatus == .expired { return 1 }
            if let msg = q.credentialMessage {
                if msg.hasPrefix("Network error") { return 3 }
                if msg.hasPrefix("API error (HTTP 5") { return 2 }
            }
            return 4
        }

        var firstError: SubscriptionQuota?
        for host in hosts {
            let result = await querySingleHost(host: host, key: key)
            if result.success {
                return result
            }
            if shouldFallBack(result) {
                if firstError == nil || priority(result) < priority(firstError!) {
                    firstError = result
                }
                continue
            }
            return result
        }
        return firstError ?? Self.error(status: .valid, message: "Unknown error")
    }

    private func shouldFallBack(_ result: SubscriptionQuota) -> Bool {
        // Auth failures → try second host (different account might be configured).
        if result.credentialStatus == .expired { return true }
        guard let msg = result.credentialMessage else { return false }
        // Network error or HTTP 5xx.
        if msg.hasPrefix("Network error") { return true }
        if msg.hasPrefix("API error (HTTP 5") { return true }
        // 200 with success:false + auth keyword in msg.
        if msg.hasPrefix("API error:"), isAuthKeyword(msg) {
            return true
        }
        return false
    }

    private func isAuthKeyword(_ msg: String) -> Bool {
        // Narrow phrases only — bare "token" matches quota-exhaustion messages
        // like "token quota exceeded" which should NOT trigger fallback.
        let lower = msg.lowercased()
        let phrases = ["invalid api key", "unauthorized", "invalid token", "expired token", "authentication failed"]
        return phrases.contains(where: { lower.contains($0) })
    }

    private func querySingleHost(host: String, key: String) async -> SubscriptionQuota {
        let url = URL(string: "\(host)/api/monitor/usage/quota/limit")!
        // Zhipu quirks: Authorization is the raw key (no Bearer), and the GET
        // still needs Content-Type + Accept-Language.
        let headers = [
            HTTPHeader.authorization: key,
            HTTPHeader.contentType: "application/json",
            "Accept-Language": "en-US,en"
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
            return Self.error(status: .valid, message: "API error (HTTP \(status))")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(status: .valid, message: "Failed to parse API response")
        }

        // Business-level error: success:false with msg.
        if let success = root["success"] as? Bool, !success {
            let msg = (root["msg"] as? String) ?? "Unknown error"
            return Self.error(status: .valid, message: "API error: \(msg)")
        }

        guard let dataObj = root["data"] as? [String: Any] else {
            return Self.error(status: .valid, message: "Missing 'data' field in response")
        }

        let tiers = parseTiers(data: dataObj)
        let level = (dataObj["level"] as? String)

        return SubscriptionQuota(
            credentialStatus: .valid,
            credentialMessage: level,
            success: true,
            tiers: tiers,
            extraUsage: nil,
            error: nil,
            queriedAt: Date()
        )
    }

    // Collect TOKENS_LIMIT entries; sort by nextResetTime ascending; earliest
    // becomes five_hour, latest becomes weekly_limit. nextResetTime is epoch
    // millis. Old plans return 1 entry (degrades to five_hour only).
    private func parseTiers(data: [String: Any]) -> [QuotaTier] {
        guard let limits = data["limits"] as? [[String: Any]] else { return [] }

        var entries: [(resetMs: Int?, percent: Double)] = []
        for item in limits {
            guard let type = item["type"] as? String,
                  type.caseInsensitiveCompare("TOKENS_LIMIT") == .orderedSame
            else { continue }
            let percent = (item["percentage"] as? Double) ?? 0
            let resetMs = item["nextResetTime"] as? Int
            entries.append((resetMs, percent))
        }

        // Entries without resetTime sort first (treated as 5h window); otherwise
        // ascending by resetMs.
        entries.sort { a, b in
            switch (a.resetMs, b.resetMs) {
            case (nil, nil): return false
            case (nil, _): return true
            case (_, nil): return false
            case (let a?, let b?): return a < b
            }
        }

        var tiers: [QuotaTier] = []
        for (idx, entry) in entries.enumerated() {
            let name: String
            switch idx {
            case 0: name = QuotaTier.fiveHour
            case 1: name = QuotaTier.weeklyLimit
            default: continue
            }
            let reset = entry.resetMs.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
            tiers.append(QuotaTier(name: name, utilization: entry.percent, resetsAt: reset))
        }
        return tiers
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
