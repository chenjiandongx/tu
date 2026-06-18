import Foundation
import Testing
@testable import tu

// APIKeyResolver.resolve(openCode:providerID:envVars:) is a 10-LOC pure
// function with documented precedence (OpenCode auth.json beats env vars)
// that no existing test pins directly — GLM/Kimi tests exercise the env-var
// path but never assert the OpenCode-wins-when-both-present case.

private func makeAuthFile(_ entries: [String: [String: String]]) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("auth-\(UUID().uuidString).json")
    let data = try JSONSerialization.data(withJSONObject: entries)
    try data.write(to: url)
    return url
}

@Test func testResolvePrefersOpenCodeOverEnv() throws {
    let url = try makeAuthFile(["kimi-for-coding": ["type": "api", "key": "opencode-key"]])
    defer { try? FileManager.default.removeItem(at: url) }
    let store = OpenCodeAuthStore(path: url)

    setenv("KIMI_API_KEY", "env-key", 1)
    defer { unsetenv("KIMI_API_KEY") }

    let resolved = APIKeyResolver.resolve(openCode: store,
                                          providerID: "kimi-for-coding",
                                          envVars: ["KIMI_API_KEY"])
    #expect(resolved == "opencode-key")
}

@Test func testResolveFallsBackToFirstEnvVar() throws {
    let url = try makeAuthFile([:])
    defer { try? FileManager.default.removeItem(at: url) }
    let store = OpenCodeAuthStore(path: url)

    setenv("FIRST_VAR", "first-val", 1)
    setenv("SECOND_VAR", "second-val", 1)
    defer { unsetenv("FIRST_VAR"); unsetenv("SECOND_VAR") }

    let resolved = APIKeyResolver.resolve(openCode: store,
                                          providerID: "kimi-for-coding",
                                          envVars: ["FIRST_VAR", "SECOND_VAR"])
    #expect(resolved == "first-val")
}

@Test func testResolveReturnsNilWhenAllEmpty() throws {
    let url = try makeAuthFile([:])
    defer { try? FileManager.default.removeItem(at: url) }
    let store = OpenCodeAuthStore(path: url)

    let resolved = APIKeyResolver.resolve(openCode: store,
                                          providerID: "kimi-for-coding",
                                          envVars: ["DEFINITELY_UNSET_VAR_XYZ"])
    #expect(resolved == nil)
}

@Test func testResolveIgnoresEmptyKeyInOpenCode() throws {
    // OpenCode entry exists but key is empty — must NOT short-circuit and
    // hide the env-var fallback.
    let url = try makeAuthFile(["kimi-for-coding": ["type": "api", "key": ""]])
    defer { try? FileManager.default.removeItem(at: url) }
    let store = OpenCodeAuthStore(path: url)

    setenv("KIMI_API_KEY", "env-key", 1)
    defer { unsetenv("KIMI_API_KEY") }

    let resolved = APIKeyResolver.resolve(openCode: store,
                                          providerID: "kimi-for-coding",
                                          envVars: ["KIMI_API_KEY"])
    #expect(resolved == "env-key")
}
