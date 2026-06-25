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
    // The resolved path must always live under Application Support, regardless
    // of the sandbox state — fallback only changes whether the path is
    // `~/Library/Application Support/tu/...` (normal) vs a home-dir-resolved
    // equivalent; both end up under "Application Support/tu/".
    let url = appSupportFile("x")
    #expect(url.path.contains("Application Support"))
    #expect(url.path.contains("/tu/"))
}
