import Foundation
import SQLite3
import Testing
@testable import tu

// Build a real providers table via the SQLite C API — CCSwitchStore reads
// raw rows, so fixtures must be real rows, not stubs. Only the columns
// CCSwitchStore reads are populated.
func makeCCSwitchDB(rows: [(config: String, isCurrent: Int)], prefix: String = "cc-switch") throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString).db")
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else {
        sqlite3_close(db)
        throw NSError(domain: "ccswitch-fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "open failed"])
    }
    defer { sqlite3_close(db) }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw NSError(domain: "ccswitch-fixture", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    try exec("CREATE TABLE providers (settings_config TEXT NOT NULL, is_current INTEGER NOT NULL DEFAULT 0);")
    for row in rows {
        let escaped = row.config.replacingOccurrences(of: "'", with: "''")
        try exec("INSERT INTO providers (settings_config, is_current) VALUES ('\(escaped)', \(row.isCurrent));")
    }
    return url
}

@Suite struct CCSwitchStoreTests {
    private static func goConfig(_ base: String, key: String? = "go-key") -> String {
        let keyField = key.map { ",\"ANTHROPIC_API_KEY\":\"\($0)\"" } ?? ""
        return "{\"env\":{\"ANTHROPIC_BASE_URL\":\"\(base)\"\(keyField)}}"
    }

    @Test func readsGoGatewayKeys() throws {
        let url = try makeCCSwitchDB(rows: [
            (Self.goConfig("https://api.kimi.com/anthropic"), 1),
            (Self.goConfig("https://opencode.ai/zen/go"), 0)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys() == ["go-key"])
    }

    @Test func acceptsInferenceGoPath() throws {
        let url = try makeCCSwitchDB(rows: [
            (Self.goConfig("https://opencode.ai/inference/go"), 0)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys() == ["go-key"])
    }

    // Plain /zen is the pay-as-you-go product — its keys cannot query the Go
    // usage endpoint, so they must not be offered as candidates.
    @Test func rejectsZenPayAsYouGoPath() throws {
        let url = try makeCCSwitchDB(rows: [
            (Self.goConfig("https://opencode.ai/zen"), 1)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys().isEmpty)
    }

    @Test func rejectsLookalikeHost() throws {
        let url = try makeCCSwitchDB(rows: [
            (Self.goConfig("https://opencode.ai.evil.example/zen/go"), 1)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys().isEmpty)
    }

    @Test func authTokenFallsBackWhenAPIKeyMissing() throws {
        let url = try makeCCSwitchDB(rows: [
            ("{\"env\":{\"ANTHROPIC_BASE_URL\":\"https://opencode.ai/zen/go\",\"ANTHROPIC_AUTH_TOKEN\":\"token-key\"}}", 0)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys() == ["token-key"])
    }

    // The active provider's key leads the candidate chain.
    @Test func currentProviderFirst() throws {
        let url = try makeCCSwitchDB(rows: [
            (Self.goConfig("https://opencode.ai/zen/go", key: "older-key"), 0),
            (Self.goConfig("https://opencode.ai/zen/go", key: "active-key"), 1)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys() == ["active-key", "older-key"])
    }

    // A broken row is skipped individually; healthy rows still surface.
    @Test func malformedRowDoesNotWipeOthers() throws {
        let url = try makeCCSwitchDB(rows: [
            ("{broken json", 0),
            (Self.goConfig("https://opencode.ai/zen/go"), 1),
            ("{\"env\":{\"ANTHROPIC_BASE_URL\":\"https://opencode.ai/zen/go\"}}", 0)
        ])
        #expect(CCSwitchStore(path: url).goAPIKeys() == ["go-key"])
    }

    @Test func missingFileIsEmpty() {
        let store = CCSwitchStore(path: URL(fileURLWithPath: "/nonexistent/cc-switch/cc-switch.db"))
        #expect(store.goAPIKeys().isEmpty)
    }

    @Test func nonSQLiteFileIsEmpty() throws {
        let url = try tempFile(containing: "not a database", prefix: "cc-switch-bad")
        #expect(CCSwitchStore(path: url).goAPIKeys().isEmpty)
    }
}
