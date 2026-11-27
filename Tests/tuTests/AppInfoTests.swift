import Foundation
import Testing
@testable import tu

@Suite struct AppInfoTests {
    @Test func readsVersionFromBundle() throws {
        let bundle = try makeTestBundle(plist: [
            "CFBundleShortVersionString": "20261127-abc12345",
            "CFBundleVersion": "42",
            "GitSHA": "abc12345"
        ])
        #expect(AppInfo.version(in: bundle) == "20261127-abc12345")
        #expect(AppInfo.build(in: bundle) == "42")
        #expect(AppInfo.gitSHA(in: bundle) == "abc12345")
        #expect(AppInfo.displayVersion(in: bundle) == "20261127-abc12345")
    }

    @Test func displayVersionAppendsSHAWhenNotEmbedded() throws {
        let bundle = try makeTestBundle(plist: [
            "CFBundleShortVersionString": "1.2.3",
            "GitSHA": "abc12345"
        ])
        #expect(AppInfo.displayVersion(in: bundle) == "1.2.3 (abc12345)")
    }

    @Test func versionFallsBackOnMissingKey() throws {
        let bundle = try makeTestBundle(plist: [:])
        #expect(AppInfo.version(in: bundle) == "0.0.0")
        #expect(AppInfo.build(in: bundle) == "0")
        #expect(AppInfo.gitSHA(in: bundle) == "unknown")
        #expect(AppInfo.displayVersion(in: bundle) == "0.0.0")
    }
}

// Bundle(path:) returns nil for non-bundle directories, so we synthesize a
// minimal bundle layout in NSTemporaryDirectory() and load via Bundle(url:).
private func makeTestBundle(plist: [String: String]) throws -> Bundle {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("appinfo-\(UUID().uuidString).bundle", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let contents = dir.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)

    var dict: [String: Any] = [
        "CFBundleIdentifier": "com.test.appinfo",
        "CFBundlePackageType": "BNDL"
    ]
    plist.forEach { dict[$0.key] = $0.value }
    let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))

    guard let bundle = Bundle(url: dir) else {
        throw NSError(domain: "AppInfoTests", code: 1, userInfo: nil)
    }
    return bundle
}
