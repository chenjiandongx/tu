import Foundation

// Persists last-known quota snapshots for instant cold-start display. Lives
// outside cache.db because quota state is network-derived (not rebuildable
// from source files), so it must not trigger the schema-wipe + rebuild that
// CacheStore applies.
final class QuotaCache: Sendable {
    private let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            // Fallback replicates the full path: NSHomeDirectory() alone drops
            // Library/Application Support and would write quota.json to ~/.
            let dir: URL
            if let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                dir = base.appendingPathComponent("tu", isDirectory: true)
            } else {
                dir = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Application Support/tu", isDirectory: true)
            }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("quota.json")
        }
    }

    func load() -> [QuotaAgent: SubscriptionQuota] {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONDecoder().decode([String: SubscriptionQuota].self, from: data)
        else { return [:] }
        var result: [QuotaAgent: SubscriptionQuota] = [:]
        for (key, value) in obj {
            if let agent = QuotaAgent(rawValue: key) {
                result[agent] = value
            }
        }
        return result
    }

    // Called from exactly one place (WallViewModel.refreshQuotas) after the
    // TaskGroup completes — never from individual fetcher completions. JSON
    // encoding + atomic write is ~10-50ms; dispatched off MainActor so the
    // popover doesn't stutter.
    func save(_ snapshot: [QuotaAgent: SubscriptionQuota]) async {
        var encoded: [String: SubscriptionQuota] = [:]
        for (k, v) in snapshot {
            encoded[k.rawValue] = v
        }
        let url = self.url
        await Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(encoded) else { return }
            try? data.write(to: url, options: .atomic)
        }.value
    }
}
