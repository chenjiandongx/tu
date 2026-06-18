import Foundation

enum AppInfo {
    static var version: String { version(in: .main) }
    static var build: String { build(in: .main) }
    static var gitSHA: String { gitSHA(in: .main) }

    static func version(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    static func build(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }

    static func gitSHA(in bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["GitSHA"] as? String) ?? "unknown"
    }
}
