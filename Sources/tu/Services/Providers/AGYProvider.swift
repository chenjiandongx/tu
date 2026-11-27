import Foundation
import SQLite3

// JSONSerialization + [String: Any] parsing is deliberate, not a smell.
// Codable was benchmarked and rejected — per-key decode overhead doesn't
// fit the budget for these high-volume JSONL parsers. Do not refactor.

// Antigravity CLI and Desktop each write one append-ordered transcript per conversation
// under their own ~/.gemini/antigravity{,-cli}/brain/<id>/.system_generated/logs/
// transcript.jsonl. `transcript_full.jsonl` carries identical token fields with
// untruncated tool outputs, so we read the compact `transcript.jsonl` only.
//
// `PLANNER_RESPONSE` rows carry per-request usage and `model`; `CHECKPOINT` rows
// are context-compaction LLM calls that carry usage without a `model` field and
// inherit the last seen `PLANNER_RESPONSE` model in the same transcript.
// `input_tokens` is already uncached input (excludes `cache_read_tokens`),
// matching Claude Code and DSH bucket semantics.
//
// Workspace paths (`workspace_uris`) and session titles live in the sibling
// SQLite index `conversation_summaries.db` in each source directory.
struct AGYProvider: AgentProvider {
    let agent: Agent = .agy
    private let sources: [AGYSource]

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.init(
            baseURL: home.appendingPathComponent(".gemini/antigravity-cli"),
            desktopBaseURL: home.appendingPathComponent(".gemini/antigravity")
        )
    }

    init(baseURL: URL, desktopBaseURL: URL? = nil) {
        var sources = [AGYSource(baseURL: baseURL, appDataDir: "antigravity-cli")]
        if let desktopBaseURL {
            sources.append(AGYSource(baseURL: desktopBaseURL, appDataDir: "antigravity"))
        }
        self.sources = sources
    }

    var isAvailable: Bool { sources.contains { $0.isAvailable } }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        sources.flatMap { $0.enumerateFiles() }
    }

    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] {
        sources.flatMap { $0.enumerateSessionMetaFiles() }
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var messages: [AssistantMessage] = []
        for source in sources {
            let sourceFiles = source.transcriptFiles(in: files)
            guard !sourceFiles.isEmpty else { continue }
            messages.append(contentsOf: try await source.parseFiles(sourceFiles))
        }
        return messages
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        var meta: [SessionMeta] = []
        for source in sources {
            meta.append(contentsOf: try await source.parseSessionMeta(files))
        }
        return meta
    }

    static func parseSQLiteTimestamp(
        _ raw: String,
        fmtFull: ISO8601DateFormatter,
        fmtBasic: ISO8601DateFormatter
    ) -> TimeInterval? {
        AGYSource.parseSQLiteTimestamp(raw, fmtFull: fmtFull, fmtBasic: fmtBasic)
    }
}

private struct AGYSource: Sendable {
    let baseURL: URL
    let appDataDir: String
    private let connection = SQLiteReadConnection()

    init(baseURL: URL, appDataDir: String) {
        self.baseURL = baseURL
        self.appDataDir = appDataDir
    }

    func transcriptFiles(in files: [(path: String, mtime: Int)]) -> [(path: String, mtime: Int)] {
        // Directory enumeration can resolve /var to /private/var on macOS.
        let prefix = brainURL.resolvingSymlinksInPath().path + "/"
        return files.filter { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path.hasPrefix(prefix) }
    }

    private var brainURL: URL {
        baseURL.appendingPathComponent("brain", isDirectory: true)
    }

    private var summariesDBURL: URL {
        baseURL.appendingPathComponent("conversation_summaries.db")
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: brainURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: brainURL, includingPropertiesForKeys: nil) else { return [] }
        var results: [(path: String, mtime: Int)] = []
        for entry in entries where entry.hasDirectoryPath {
            let transcript = entry
                .appendingPathComponent(".system_generated/logs/transcript.jsonl")
            guard fm.fileExists(atPath: transcript.path) else { continue }
            results.append((path: transcript.path, mtime: transcript.fileMtime))
        }
        return results
    }

    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        let dbURL = summariesDBURL
        guard fm.fileExists(atPath: dbURL.path) else { return [] }
        let walURL = URL(fileURLWithPath: dbURL.path + "-wal")
        let walMtime = fm.fileExists(atPath: walURL.path) ? walURL.fileMtime : 0
        return [(path: dbURL.path, mtime: max(dbURL.fileMtime, walMtime))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        let summaries = try readWorkspaceSummaries()
        var results: [AssistantMessage] = []
        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                let url = URL(fileURLWithPath: file.path)
                let sessionId = Self.sessionId(from: url)
                let projectPath = Self.resolveProjectPath(for: sessionId, in: summaries)
                group.addTask {
                    FileParser.parseFile(url, sessionId: sessionId, projectPath: projectPath)
                }
            }
            for await messages in group {
                results.append(contentsOf: messages)
            }
        }
        return results
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        let dbURL = summariesDBURL
        guard let metaFile = files.first(where: { $0.path == dbURL.path }),
              FileManager.default.fileExists(atPath: dbURL.path) else { return [] }

        let db = try openDatabase()
        guard try tableExists("conversation_summaries", db: db) else { return [] }

        // A source index can include the other app's conversations for import.
        // Only its own rows (plus legacy rows without a source) belong here.
        let sql = """
            SELECT conversation_id, title, last_modified_time
            FROM conversation_summaries
            WHERE title != '' AND (app_data_dir IS NULL OR app_data_dir IN (?, ''))
            """
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, appDataDir, -1, sqliteTransient)

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic
        let fallbackMtime = TimeInterval(metaFile.mtime)

        var results: [SessionMeta] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return results }
            guard step == SQLITE_ROW else { throw queryError(db: db) }
            guard let idPtr = sqlite3_column_text(stmt, 0),
                  let titlePtr = sqlite3_column_text(stmt, 1) else { continue }
            let id = String(cString: idPtr)
            let title = String(cString: titlePtr).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !title.isEmpty else { continue }

            let rawTime = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
            let capturedAt = rawTime.flatMap { Self.parseSQLiteTimestamp($0, fmtFull: fmtFull, fmtBasic: fmtBasic) }
                ?? fallbackMtime
            results.append(SessionMeta(sessionId: id, agent: .agy, title: title, capturedAt: capturedAt))
        }
    }

    // MARK: - Summary index helpers

    private struct WorkspaceSummary: Sendable {
        let projectPath: String
        let parentId: String
    }

    private func readWorkspaceSummaries() throws -> [String: WorkspaceSummary] {
        guard FileManager.default.fileExists(atPath: summariesDBURL.path) else { return [:] }
        let db = try openDatabase()
        guard try tableExists("conversation_summaries", db: db) else { return [:] }

        let stmt = try prepare(
            """
            SELECT conversation_id, workspace_uris, parent_conversation_id
            FROM conversation_summaries
            WHERE app_data_dir IS NULL OR app_data_dir IN (?, '')
            """,
            db: db
        )
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, appDataDir, -1, sqliteTransient)
        var map: [String: WorkspaceSummary] = [:]
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return map }
            guard step == SQLITE_ROW else { throw queryError(db: db) }
            guard let idPtr = sqlite3_column_text(stmt, 0) else { continue }
            let id = String(cString: idPtr)
            let rawURIs = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let parentId = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            map[id] = WorkspaceSummary(
                projectPath: Self.parseFirstWorkspacePath(rawURIs),
                parentId: parentId
            )
        }
    }

    private func tableExists(_ table: String, db: OpaquePointer) throws -> Bool {
        let stmt = try prepare("SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?)", db: db)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, table, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw queryError(db: db) }
        return sqlite3_column_int(stmt, 0) == 1
    }

    private func openDatabase() throws -> OpaquePointer {
        guard let db = connection.open(path: summariesDBURL.path) else {
            throw AGYProviderError.openFailed(summariesDBURL.path)
        }
        return db
    }

    private func prepare(_ sql: String, db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw queryError(db: db)
        }
        return stmt
    }

    private func queryError(db: OpaquePointer) -> AGYProviderError {
        .queryFailed(String(cString: sqlite3_errmsg(db)))
    }

    // transcript.jsonl → logs → .system_generated → <conversation-id>
    private static func sessionId(from transcriptURL: URL) -> String {
        transcriptURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .lastPathComponent
    }

    // Subagent conversations can leave `workspace_uris` empty while linking to
    // their parent via `parent_conversation_id`; walk up with cycle protection.
    private static func resolveProjectPath(for sessionId: String, in summaries: [String: WorkspaceSummary]) -> String {
        var current = sessionId
        var visited: Set<String> = []
        while visited.insert(current).inserted, let entry = summaries[current] {
            if !entry.projectPath.isEmpty { return entry.projectPath }
            guard !entry.parentId.isEmpty else { break }
            current = entry.parentId
        }
        return ""
    }

    // `workspace_uris` is a JSON string array like `["file:///Users/a/proj"]`.
    static func parseFirstWorkspacePath(_ raw: String) -> String {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let uris = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return ""
        }
        for uri in uris {
            if let url = URL(string: uri), url.isFileURL, !url.path.isEmpty {
                return url.path
            }
            if uri.hasPrefix("/") {
                return uri
            }
        }
        return ""
    }

    // SQLite datetimes arrive as `2026-11-27 04:33:48.117438+00:00` (space
    // separator instead of ISO-8601 `T`).
    static func parseSQLiteTimestamp(
        _ raw: String,
        fmtFull: ISO8601DateFormatter,
        fmtBasic: ISO8601DateFormatter
    ) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized: String
        if let spaceIdx = trimmed.firstIndex(of: " "), trimmed.distance(from: trimmed.startIndex, to: spaceIdx) == 10 {
            var copy = trimmed
            copy.replaceSubrange(spaceIdx...spaceIdx, with: "T")
            normalized = copy
        } else {
            normalized = trimmed
        }
        return parseTimestamp(normalized, formatterFull: fmtFull, formatterBasic: fmtBasic)?.timestamp
    }
}

private enum AGYProviderError: LocalizedError {
    case openFailed(String)
    case queryFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let path): "Could not open AGY database at \(path)"
        case .queryFailed(let message): "Could not read AGY database: \(message)"
        }
    }
}

private enum FileParser {
    static func parseFile(_ url: URL, sessionId: String, projectPath: String) -> [AssistantMessage] {
        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var messages: [AssistantMessage] = []
        var lastKnownModel: String?

        JSONLEnumeration.forEachLine(in: url) { lineData in
            guard let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  json["status"] as? String == "DONE",
                  let type = json["type"] as? String,
                  type == "PLANNER_RESPONSE" || type == "CHECKPOINT"
            else { return true }

            let model: String
            if let rawModel = json["model"] as? String, !rawModel.isEmpty {
                model = rawModel
                lastKnownModel = rawModel
            } else {
                model = lastKnownModel ?? "unknown"
            }

            let input = max(0, json["input_tokens"] as? Int ?? 0)
            let output = max(0, json["output_tokens"] as? Int ?? 0)
            let cacheRead = max(0, json["cache_read_tokens"] as? Int ?? 0)
            let cacheCreation = max(0, json["cache_creation_tokens"] as? Int ?? 0)
            guard input > 0 || output > 0 || cacheRead > 0 || cacheCreation > 0 else { return true }

            guard let parsed = parseTimestamp(json["created_at"], formatterFull: fmtFull, formatterBasic: fmtBasic),
                  !parsed.date.isEmpty
            else { return true }

            let dedupKey: String
            if let stepIndex = json["step_index"] as? Int {
                dedupKey = "\(sessionId)|\(stepIndex)"
            } else {
                dedupKey = [sessionId, stringifyTimestamp(json["created_at"]), model,
                            String(input), String(output), String(cacheRead), String(cacheCreation)]
                    .joined(separator: "|")
            }

            messages.append(AssistantMessage(
                agent: .agy,
                date: parsed.date,
                hour: parsed.hour,
                sessionId: sessionId,
                projectPath: projectPath,
                model: model,
                inputTokens: input,
                outputTokens: output,
                cacheCreationTokens: cacheCreation,
                cacheReadTokens: cacheRead,
                dedupKey: dedupKey,
                filePath: url.path,
                timestamp: parsed.timestamp
            ))
            return true
        }
        return messages
    }
}
