import Foundation
import Testing
@testable import tu

// SettingsStore persistence isn't tested here because the store hardcodes its
// path to `~/Library/Application Support/tu/settings.json` — exercising it for
// real would clobber the user's actual app settings, and the project rule is
// "real types, not stubs" (so injecting a path is out of scope for this pass).
// The store's static helpers (`sanitize`, `defaultUsername`, `maxUsernameLength`)
// are pure and safe to cover directly.

@Test func testSettingsStoreDefaultUsernameIsVibeCoder() {
    #expect(SettingsStore.defaultUsername == "vibe-coder")
}

@Test func testSettingsStoreMaxUsernameLengthIs64() {
    #expect(SettingsStore.maxUsernameLength == 64)
}

@Test func testSettingsStoreSanitizeStripsDotsAndSpaces() {
    // Allow-list is [a-zA-Z0-9_-]; dots and spaces are NOT in it.
    #expect(SettingsStore.sanitize("user.name") == "username")
    #expect(SettingsStore.sanitize("hello world") == "helloworld")
}

@Test func testSettingsStoreSanitizeReturnsEmptyForAllInvalidInput() {
    #expect(SettingsStore.sanitize("") == "")
    #expect(SettingsStore.sanitize("!!!") == "")
    #expect(SettingsStore.sanitize("@#$%^&*()") == "")
}

@Test func testSettingsStoreSanitizeTruncatesBeyondLimit() {
    let tooLong = String(repeating: "a", count: SettingsStore.maxUsernameLength + 10)
    let result = SettingsStore.sanitize(tooLong)
    #expect(result.count == SettingsStore.maxUsernameLength)
}

@Test func testSettingsStoreSanitizeKeepsUnicodeStrippedToAsciiOnly() {
    // Allow-list is ASCII-only; Unicode letters and emoji get dropped.
    #expect(SettingsStore.sanitize("café") == "caf")
    #expect(SettingsStore.sanitize("user😀name") == "username")
}
