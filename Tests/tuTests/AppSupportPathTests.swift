import Foundation
import Testing
@testable import tu

@Test func testAppSupportFileResolvesUnderTuSubdirectory() {
    let url = appSupportFile("cache.db")
    let path = url.path
    #expect(path.hasSuffix("/tu/cache.db"))
}

@Test func testAppSupportFilePreservesFilename() {
    for name in ["settings.json", "pricing.json", "cache.db", "sessions.log"] {
        let url = appSupportFile(name)
        #expect(url.lastPathComponent == name)
    }
}

@Test func testAppSupportFileAlwaysUnderApplicationSupport() {
    // Sandbox fallback must not escape the `Application Support/tu/` root.
    let url = appSupportFile("x")
    #expect(url.path.contains("Application Support"))
    #expect(url.path.contains("/tu/"))
}
