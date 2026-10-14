import Foundation

struct SubscriptionQuota: Codable, Sendable {
    var credentialStatus: CredentialStatus
    var credentialMessage: String?
    var success: Bool
    var tiers: [QuotaTier]
    var extraUsage: ExtraUsage?
    var error: String?
    var queriedAt: Date?
}

enum CredentialStatus: String, Codable, Sendable {
    case valid, expired, notFound, parseError
}

struct QuotaTier: Codable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let utilization: Double
    let resetsAt: Date?
}

extension QuotaTier {
    static let fiveHour = "five_hour"
    static let sevenDay = "seven_day"
    static let weeklyLimit = "weekly_limit"
    static let monthlyLimit = "monthly_limit"
    static let sevenDayOpus = "seven_day_opus"
    static let sevenDaySonnet = "seven_day_sonnet"
}

struct ExtraUsage: Codable, Sendable {
    let isEnabled: Bool
    let monthlyLimit: Double?
    let usedCredits: Double?
    let utilization: Double?
    let currency: String?
}
