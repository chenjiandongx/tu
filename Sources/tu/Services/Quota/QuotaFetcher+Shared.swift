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
}
