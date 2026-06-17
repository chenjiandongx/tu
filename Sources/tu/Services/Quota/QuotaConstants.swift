import Foundation

// External subscription-plan identifiers consumed by OpenCodeAuthStore.
// These are not provider identifiers — they correspond to entries in
// OpenCode's auth.json keyed by `type == "api"`.
enum OpenCodePlanID {
    static let glm = "zai-coding-plan"
    static let kimi = "kimi-for-coding"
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
