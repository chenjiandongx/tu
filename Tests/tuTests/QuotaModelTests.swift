import Foundation
import Testing
@testable import tu

@Test func testQuotaSeverityThresholdsAtBoundaries() {
    #expect(QuotaSeverity(utilization: 0) == .normal)
    #expect(QuotaSeverity(utilization: 69.99) == .normal)
    #expect(QuotaSeverity(utilization: 70) == .warning)
    #expect(QuotaSeverity(utilization: 89.99) == .warning)
    #expect(QuotaSeverity(utilization: 90) == .critical)
    #expect(QuotaSeverity(utilization: 100) == .critical)
}

@Test func testQuotaSeverityOrdering() {
    #expect(QuotaSeverity.normal < QuotaSeverity.warning)
    #expect(QuotaSeverity.warning < QuotaSeverity.critical)
}

@Test func testSubscriptionQuotaDecoding() throws {
    let json = Data("""
    {
      "credentialStatus": "valid",
      "credentialMessage": null,
      "success": true,
      "tiers": [
        {"name": "five_hour", "utilization": 0.42, "resetsAt": null}
      ],
      "extraUsage": null,
      "error": null,
      "queriedAt": null
    }
    """.utf8)

    let decoded = try JSONDecoder().decode(SubscriptionQuota.self, from: json)
    #expect(decoded.success)
    #expect(decoded.credentialStatus == .valid)
    #expect(decoded.tiers.count == 1)
    #expect(decoded.tiers.first?.utilization == 0.42)
}

@Test func testQuotaTierIdIsName() {
    let tier = QuotaTier(name: QuotaTier.weeklyLimit, utilization: 0.5, resetsAt: nil)
    #expect(tier.id == QuotaTier.weeklyLimit)
}

@Test func testCredentialStatusRoundTrips() {
    for status in ["valid", "expired", "notFound", "parseError"] {
        #expect(CredentialStatus(rawValue: status) != nil)
    }
    #expect(CredentialStatus(rawValue: "nonsense") == nil)
}
