import Foundation

// Loads OpenCode's auth.json once at init and exposes API-key entries by
// provider id. auth.json mixes `type == "api"` entries (kimi-for-coding,
// zai-coding-plan, etc. with a `key` field) with OAuth entries (github-copilot
// with `access`/`refresh` instead). The `type == "api"` filter keeps callers
// from silently getting nil for an OAuth-configured provider.
final class OpenCodeAuthStore: Sendable {
    private let entries: [String: [String: String]]

    init(path: URL? = nil) {
        let resolved = path ?? OpenCodeAuthStore.defaultPath()
        self.entries = OpenCodeAuthStore.load(at: resolved)
    }

    func key(for providerID: String) -> String? {
        guard let entry = entries[providerID],
              entry["type"] == "api"
        else { return nil }
        return entry["key"]
    }

    // Parse each entry independently — a single mixed-type entry (e.g. OAuth
    // entries with `expires: <int>`) would break an `as? [String: [String: String]]`
    // cast on the whole dict and silently wipe all entries.
    private static func load(at url: URL?) -> [String: [String: String]] {
        guard let url, let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var result: [String: [String: String]] = [:]
        for (key, value) in obj {
            if let entry = value as? [String: Any] {
                var stringEntry: [String: String] = [:]
                for (k, v) in entry {
                    if let s = v as? String {
                        stringEntry[k] = s
                    } else {
                        // Coerce non-strings (e.g. int expires) so they survive.
                        stringEntry[k] = "\(v)"
                    }
                }
                result[key] = stringEntry
            }
        }
        return result
    }

    // Resolution order: $XDG_DATA_HOME → ~/Library/Application Support → ~/.local/share.
    static func defaultPath() -> URL? {
        if let xdg = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], !xdg.isEmpty {
            return URL(fileURLWithPath: xdg).appendingPathComponent("opencode/auth.json")
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let appSupport = home.appendingPathComponent("Library/Application Support/opencode/auth.json")
        if FileManager.default.fileExists(atPath: appSupport.path) {
            return appSupport
        }
        let localShare = home.appendingPathComponent(".local/share/opencode/auth.json")
        if FileManager.default.fileExists(atPath: localShare.path) {
            return localShare
        }
        // Prefer the macOS location even when missing so callers get a stable
        // path; the load tolerates the absence.
        return appSupport
    }
}
