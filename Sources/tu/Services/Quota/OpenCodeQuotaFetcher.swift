import Foundation

// OpenCode Go subscription usage. The endpoint is first-party but undocumented
// and reshaped once since launch, so windows parse defensively: a missing or
// unparsable window is skipped rather than failing the whole response.
final class OpenCodeQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .openCode

    private static let endpoint = URL(string: "https://opencode.ai/zen/go/v1/usage")!

    private let openCode: OpenCodeAuthStore
    private let ccSwitch: CCSwitchStore
    private let claudeSettings: ClaudeCodeSettingsStore
    private let apiClient: APIClient

    init(
        openCode: OpenCodeAuthStore = OpenCodeAuthStore(),
        ccSwitch: CCSwitchStore = CCSwitchStore(),
        claudeSettings: ClaudeCodeSettingsStore = ClaudeCodeSettingsStore(),
        apiClient: APIClient = APIClient()
    ) {
        self.openCode = openCode
        self.ccSwitch = ccSwitch
        self.claudeSettings = claudeSettings
        self.apiClient = apiClient
    }

    func fetch() async -> SubscriptionQuota {
        let keys = candidateKeys()
        guard !keys.isEmpty else {
            return Self.notFound()
        }

        for (index, key) in keys.enumerated() {
            // The usage endpoint only accepts Bearer auth — the inference side
            // (/messages) only accepts x-api-key; the two are not interchangeable.
            let headers = [
                HTTPHeader.authorization: "Bearer \(key)",
                HTTPHeader.accept: "application/json"
            ]
            do {
                let (data, http) = try await apiClient.get(url: Self.endpoint, headers: headers)
                // A stale entry in an earlier source (e.g. a retired cc-switch
                // provider) must not mask a valid key further down.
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

    // auth.json → cc-switch DB → Claude Code settings → process env. Deduped:
    // the same key often lives in several sources.
    private func candidateKeys() -> [String] {
        var keys: [String] = []
        if let key = openCode.key(for: OpenCodePlanID.openCode), !key.isEmpty {
            keys.append(key)
        }
        keys.append(contentsOf: ccSwitch.goAPIKeys())
        if let key = claudeSettings.openCodeAPIKey(), !key.isEmpty {
            keys.append(key)
        }
        if let value = ProcessInfo.processInfo.environment["OPENCODE_API_KEY"], !value.isEmpty {
            keys.append(value)
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    private func parseResponse(data: Data, status: Int) -> SubscriptionQuota {
        // 403 = valid key on a workspace without a Go subscription (e.g. a
        // Zen pay-as-you-go key) — distinct from the 401 invalid-key path.
        if status == 403 {
            return Self.error(status: .valid, message: "API key is valid but has no OpenCode Go subscription (HTTP 403)")
        }
        return parseBody(data: data, status: status, authMessage: "Authentication failed (HTTP \(status))") { root in
            guard let usage = root["usage"] as? [String: Any] else {
                return Self.error(status: .valid, message: "Unexpected usage response shape")
            }

            let windows: [(key: String, tier: String)] = [
                ("rolling", QuotaTier.fiveHour),
                ("weekly", QuotaTier.weeklyLimit),
                ("monthly", QuotaTier.monthlyLimit)
            ]
            var tiers: [QuotaTier] = []
            for window in windows {
                guard let obj = usage[window.key] as? [String: Any],
                      let percent = obj["percent"] as? Double
                else { continue }
                // At percent == 0 the upstream resetsAt is a now+window
                // placeholder, not a real countdown anchor.
                let reset = percent > 0 ? Self.isoDate(obj["resetsAt"] as? String) : nil
                tiers.append(QuotaTier(name: window.tier, utilization: percent, resetsAt: reset))
            }

            // Zero windows parsed means the undocumented shape changed again —
            // surface it instead of silently rendering an empty quota row.
            guard !tiers.isEmpty else {
                return Self.error(status: .valid, message: "Unexpected usage response shape")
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

    // resetsAt comes from JS toISOString() — fractional seconds always present;
    // the default ISO8601 options reject them, so try both. Formatters are
    // built per call — they are not Sendable, so shared statics would trip
    // strict concurrency.
    private static func isoDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        return ISO8601DateFormatter().date(from: string)
    }
}
