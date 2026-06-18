import Foundation
import Testing
@testable import tu

// Minimal conformance so we can invoke the QuotaFetcher protocol extension
// (parseResponseStatus + the notFound/error/networkError factories). The
// fetch() body is never exercised here.
private struct TestFetcher: QuotaFetcher {
    let agent: QuotaAgent = .claudeCode
    func fetch() async -> SubscriptionQuota {
        SubscriptionQuota(credentialStatus: .valid, credentialMessage: nil,
                          success: false, tiers: [], extraUsage: nil,
                          error: nil, queriedAt: nil)
    }
}

@Test func testParseResponseStatusReturnsExpiredFor401() {
    let result = TestFetcher().parseResponseStatus(401, authMessage: "Please re-login")
    #expect(result?.credentialStatus == .expired)
    #expect(result?.credentialMessage == "Please re-login")
    #expect(result?.success == false)
    #expect(result?.queriedAt != nil)
}

@Test func testParseResponseStatusReturnsExpiredFor403() {
    let result = TestFetcher().parseResponseStatus(403, authMessage: "Re-auth needed")
    #expect(result?.credentialStatus == .expired)
    #expect(result?.credentialMessage == "Re-auth needed")
}

@Test func testParseResponseStatusReturnsAPIErrorFor500() {
    let result = TestFetcher().parseResponseStatus(500, authMessage: "irrelevant")
    #expect(result?.credentialStatus == .valid)
    #expect(result?.credentialMessage == "API error (HTTP 500)")
}

@Test func testParseResponseStatusReturnsAPIErrorFor400() {
    let result = TestFetcher().parseResponseStatus(400, authMessage: "irrelevant")
    #expect(result?.credentialStatus == .valid)
    #expect(result?.credentialMessage == "API error (HTTP 400)")
}

@Test func testParseResponseStatusReturnsAPIErrorFor302() {
    let result = TestFetcher().parseResponseStatus(302, authMessage: "irrelevant")
    #expect(result?.credentialStatus == .valid)
    #expect(result?.credentialMessage == "API error (HTTP 302)")
}

@Test func testParseResponseStatusReturnsNilFor2xx() {
    #expect(TestFetcher().parseResponseStatus(200, authMessage: "x") == nil)
    #expect(TestFetcher().parseResponseStatus(201, authMessage: "x") == nil)
    #expect(TestFetcher().parseResponseStatus(299, authMessage: "x") == nil)
}

@Test func testParseResponseStatusNon2xxMessageIsExactlyStatusCode() {
    // Security invariant: error messages carry only the status code (or the
    // caller-supplied authMessage for 401/403), never echoed request data. A
    // future refactor that starts concatenating body content would fail this.
    let result500 = TestFetcher().parseResponseStatus(500, authMessage: "secret-token-abc")!
    #expect(result500.credentialMessage == "API error (HTTP 500)")
    #expect(result500.error == nil)

    let result401 = TestFetcher().parseResponseStatus(401, authMessage: "secret-token-abc")!
    #expect(result401.credentialMessage == "secret-token-abc")
    #expect(result401.error == nil)
}

@Test func testNotFoundFactoryShape() {
    let q = TestFetcher.notFound()
    #expect(q.credentialStatus == .notFound)
    #expect(q.success == false)
    #expect(q.tiers.isEmpty)
    #expect(q.queriedAt == nil)
    #expect(q.credentialMessage == nil)
    #expect(q.extraUsage == nil)
    #expect(q.error == nil)
}

@Test func testNetworkErrorFactoryMarksValid() {
    struct TestErr: LocalizedError {
        var errorDescription: String? { "boom" }
    }
    let q = TestFetcher.networkError(TestErr())
    #expect(q.credentialStatus == .valid)
    #expect(q.credentialMessage?.contains("Network error:") == true)
    #expect(q.credentialMessage?.contains("boom") == true)
    #expect(q.success == false)
}
