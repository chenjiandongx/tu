import Foundation

enum AppInfo {
    static var version: String { version(in: .main) }
    static var build: String { build(in: .main) }
    static var gitSHA: String { gitSHA(in: .main) }
    static var displayVersion: String { displayVersion(in: .main) }

    static func version(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    static func build(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }

    static func gitSHA(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["GitSHA"] as? String) ?? "unknown"
    }

    // Avoid repeating the hash when `CFBundleShortVersionString` already embeds
    // `GitSHA` (the `YYYYMMDD-<sha8>` format).
    static func displayVersion(in bundle: Bundle = .main) -> String {
        let ver = version(in: bundle)
        let sha = gitSHA(in: bundle)
        guard sha != "unknown", !sha.isEmpty, !ver.contains(sha) else { return ver }
        return "\(ver) (\(sha))"
    }
}
