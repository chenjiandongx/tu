import Foundation

// Shared factories for the 5 quota fetchers — every fetcher returned byte-identical
// SubscriptionQuota shapes from these sites.
extension QuotaFetcher {
    static func notFound() -> SubscriptionQuota {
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

    static func error(status: CredentialStatus, message: String) -> SubscriptionQuota {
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

    static func networkError(_ error: Error) -> SubscriptionQuota {
        Self.error(status: .valid, message: "Network error: \(error.localizedDescription)")
    }

    // Terminal status-code dispatch shared by every fetcher's parseResponse. The
    // authMessage is the one load-bearing per-fetcher difference (CLI re-login
    // hint vs plain string) so it stays a parameter rather than a constant.
    // Returns nil for 2xx so the caller can continue with body parsing.
    //
    // Error messages deliberately surface only the status code, never the body —
    // auth-protected endpoints can echo request headers/tokens back into the
    // response, which would then reach the UI + crash logs via credentialMessage.
    func parseResponseStatus(_ status: Int, authMessage: String) -> SubscriptionQuota? {
        if status == 401 || status == 403 {
            return Self.error(status: .expired, message: authMessage)
        }
        guard (200..<300).contains(status) else {
            return Self.error(status: .valid, message: "API error (HTTP \(status))")
        }
        return nil
    }

    // Shared response-body prelude: terminal status check + JSON decode. On
    // success, hands the root object to `shape` for provider-specific tiers.
    func parseBody(
        data: Data,
        status: Int,
        authMessage: String,
        shape: ([String: Any]) -> SubscriptionQuota
    ) -> SubscriptionQuota {
        if let terminal = parseResponseStatus(status, authMessage: authMessage) {
            return terminal
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(status: .valid, message: "Failed to parse API response")
        }
        return shape(root)
    }

    // Resets timestamps mix formats across providers: Kimi's detail.resetTime
    // carries fractional seconds (".266966Z") while its usages.*.reset_time
    // has none, and OpenCode's JS toISOString() always includes them — try
    // both parse shapes. Formatters are built per call — ISO8601DateFormatter
    // is not Sendable, so shared static instances would trip strict
    // concurrency; a shared function has no such constraint.
    static func isoDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        return ISO8601DateFormatter().date(from: string)
    }
}
