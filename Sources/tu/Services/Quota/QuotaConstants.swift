import Foundation

// External subscription-plan identifiers consumed by OpenCodeAuthStore.
// Each corresponds to an entry in OpenCode's auth.json keyed by `type == "api"`.
enum OpenCodePlanID {
    static let glm = "zai-coding-plan"
    static let kimi = "kimi-for-coding"
    static let openCode = "opencode"
}

// The OpenCode Go subscription gateway. /zen/go is the legacy path,
// /inference/go the current one; plain /zen is the pay-as-you-go product
// whose keys cannot query the Go usage endpoint, so the match is
// path-scoped, not host-scoped.
enum OpenCodeGoGateway {
    static func matches(_ baseURL: String) -> Bool {
        guard let url = URL(string: baseURL), url.host == "opencode.ai" else { return false }
        return url.path.hasPrefix("/zen/go") || url.path.hasPrefix("/inference/go")
    }
}

// HTTP header keys used across quota fetchers.
enum HTTPHeader {
    static let authorization = "Authorization"
    static let accept = "Accept"
    static let contentType = "Content-Type"
}

// Codex returns tier windows as seconds; these are the well-known values
// mapped to named tiers in CodexQuotaFetcher.tierName(forSeconds:).
enum CodexTierWindow {
    static let fiveHourSeconds = 5 * 3600
    static let sevenDaySeconds = 7 * 24 * 3600
}
