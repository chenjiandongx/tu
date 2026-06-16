import Foundation

// Network-bound quota fetchers, separate from `AgentProvider` (file-bound).
// Failures degrade gracefully: every fetcher returns a `SubscriptionQuota`
// (never throws) so a network error on one provider does not block others.
protocol QuotaFetcher: Sendable {
    var agent: QuotaAgent { get }
    func fetch() async -> SubscriptionQuota
}
