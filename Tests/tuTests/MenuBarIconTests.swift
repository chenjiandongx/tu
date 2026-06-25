import Foundation
import Testing
@testable import tu

private func quota(success: Bool = true, utilizations: [Double]) -> SubscriptionQuota {
    SubscriptionQuota(
        credentialStatus: .valid,
        credentialMessage: nil,
        success: success,
        tiers: utilizations.map { QuotaTier(name: QuotaTier.fiveHour, utilization: $0, resetsAt: nil) },
        extraUsage: nil,
        error: nil,
        queriedAt: Date()
    )
}

@Test func testMenuBarQuotaSeverityUsesHighestSuccessfulTierSeverity() {
    let quotas: [QuotaAgent: SubscriptionQuota] = [
        .claudeCode: quota(utilizations: [12]),
        .codex: quota(utilizations: [74]),
        .glm: quota(success: false, utilizations: [99])
    ]

    #expect(MenuBarQuotaSeverity.resolve(from: quotas) == .warning)
}

@Test func testMenuBarQuotaSeverityCriticalWinsOverWarning() {
    let quotas: [QuotaAgent: SubscriptionQuota] = [
        .claudeCode: quota(utilizations: [74]),
        .codex: quota(utilizations: [91])
    ]

    #expect(MenuBarQuotaSeverity.resolve(from: quotas) == .critical)
}

@Test func testMenuBarQuotaSeverityIgnoresEmptyAndFailedQuotas() {
    let quotas: [QuotaAgent: SubscriptionQuota] = [
        .claudeCode: quota(success: false, utilizations: [92]),
        .codex: quota(utilizations: [])
    ]

    #expect(MenuBarQuotaSeverity.resolve(from: quotas) == .normal)
}

@Test func testMenuBarAlertSeverityColorsArcOnly() {
    #expect(MenuBarIconTone.gridTones(for: .warning) == [.base, .base, .base, .base])
    #expect(MenuBarIconTone.gridTones(for: .critical) == [.base, .base, .base, .base])
    #expect(MenuBarIconTone.arcTone(for: .warning) == .alert)
    #expect(MenuBarIconTone.arcTone(for: .critical) == .alert)
}
