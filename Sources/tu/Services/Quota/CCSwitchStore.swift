import Foundation
import SQLite3

// Reads OpenCode Go gateway keys from cc-switch's provider database. cc-switch
// users keep the subscription as a Claude provider whose env.ANTHROPIC_BASE_URL
// points at opencode.ai/zen/go — the key never lands in OpenCode's own
// auth.json, so this store is their primary credential source. Loaded once at
// init; read-only, cc-switch owns the writes.
final class CCSwitchStore: Sendable {
    private let keys: [String]

    init(path: URL? = nil) {
        let resolved = path ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cc-switch/cc-switch.db")
        self.keys = CCSwitchStore.loadKeys(at: resolved)
    }

    func goAPIKeys() -> [String] {
        keys
    }

    // One row per provider; settings_config holds
    // {"env":{"ANTHROPIC_BASE_URL":"...","ANTHROPIC_API_KEY":"..."}}.
    // is_current DESC puts the active provider's key first when several match;
    // malformed rows are skipped individually so a broken entry cannot wipe
    // the rest.
    private static func loadKeys(at url: URL) -> [String] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }

        let query = "SELECT settings_config FROM providers ORDER BY is_current DESC, rowid"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            return []
        }
        defer { sqlite3_finalize(stmt) }

        var result: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let text = sqlite3_column_text(stmt, 0) else { continue }
            let data = Data(String(cString: text).utf8)
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let env = root["env"] as? [String: Any],
                  let base = env["ANTHROPIC_BASE_URL"] as? String,
                  OpenCodeGoGateway.matches(base)
            else { continue }
            let key = (env["ANTHROPIC_API_KEY"] ?? env["ANTHROPIC_AUTH_TOKEN"]) as? String
            if let key, !key.isEmpty {
                result.append(key)
            }
        }
        return result
    }
}
