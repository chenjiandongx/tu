import Foundation

// Shared factories for the 5 quota fetchers. Every fetcher returned byte-identical
// SubscriptionQuota shapes from these sites; lifting them to a protocol extension
// removes ~200 LOC of copy-paste without changing the wire shape.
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
}
