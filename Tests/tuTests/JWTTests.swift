import Foundation
import Testing
@testable import tu

// JWT.payloadDictionary(_:) is a 22-LOC pure base64URL decoder only reached
// indirectly via one Codex test. These tests pin the decoder's branches:
// segment-count guard, base64URL → standard substitution, padding math,
// JSON parsing, and dict-shape filter.

private func b64url(_ s: String) -> String {
    // Standard base64 then convert to base64URL (no padding), mirroring JWT wire format.
    Data(s.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

@Test func testPayloadDecodesStandardJWT() {
    let header = b64url("{\"alg\":\"HS256\",\"typ\":\"JWT\"}")
    let payload = b64url("{\"chatgpt_plan_type\":\"pro\",\"iat\":1700000000}")
    let sig = b64url("signature")
    let jwt = "\(header).\(payload).\(sig)"

    let dict = JWT.payloadDictionary(jwt)
    #expect(dict != nil)
    #expect(dict?["chatgpt_plan_type"] as? String == "pro")
    #expect(dict?["iat"] as? Int == 1700000000)
}

@Test func testPayloadReturnsNilForTwoSegmentString() {
    let jwt = "\(b64url("header")).\(b64url("payload"))"
    #expect(JWT.payloadDictionary(jwt) == nil)
}

@Test func testPayloadReturnsNilForOneSegmentString() {
    #expect(JWT.payloadDictionary(b64url("header")) == nil)
}

@Test func testPayloadReturnsNilForNonJSONPayload() {
    // 3 segments but payload bytes don't form valid JSON.
    let header = b64url("{\"alg\":\"HS256\"}")
    let payload = b64url("not json at all")
    let sig = b64url("sig")
    let jwt = "\(header).\(payload).\(sig)"
    #expect(JWT.payloadDictionary(jwt) == nil)
}

@Test func testPayloadReturnsNilForNonDictJSON() {
    // Valid JSON array — the cast to [String: Any] must fail.
    let header = b64url("{\"alg\":\"HS256\"}")
    let payload = b64url("[1,2,3]")
    let sig = b64url("sig")
    let jwt = "\(header).\(payload).\(sig)"
    #expect(JWT.payloadDictionary(jwt) == nil)
}
