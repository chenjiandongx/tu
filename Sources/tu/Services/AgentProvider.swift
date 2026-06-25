import Foundation

/// Per-CLI adapter: enumerates local JSONL files, parses messages and session metadata, optionally supports incremental reads.
protocol AgentProvider: Sendable {
    var agent: Agent { get }
    var isAvailable: Bool { get }
    func enumerateFiles() -> [(path: String, mtime: Int)]
    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)]
    func enumerateActiveFiles() -> [(path: String, mtime: Int)]
    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage]
    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta]
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta])
    var supportsIncremental: Bool { get }
    func parseIncremental(since: Int) throws -> [AssistantMessage]
}

extension AgentProvider {
    var supportsIncremental: Bool { false }
    func parseIncremental(since: Int) throws -> [AssistantMessage] { [] }

    // Default: no native session title metadata. Providers that emit titles override.
    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] { [] }
    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] { [] }

    // Default fallback: parse messages and metadata separately. Providers
    // where message and metadata share the same JSONL files (e.g. Claude)
    // override to merge into a single streaming pass.
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        let messages = try await parseFiles(messageFiles)
        let meta = try await parseSessionMeta(messageFiles + metadataFiles)
        return (messages, meta)
    }

    // Override to exclude files whose mtime does not reflect user activity
    // (e.g. archive move targets whose mtime bumps to the rename time).
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] { enumerateFiles() }

    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool {
        let files = enumerateActiveFiles()
        return ActiveSessionDetector.isWorking(files: files, now: now, threshold: threshold)
    }
}

// Last-write-wins upsert for per-session metadata accumulators.
// Ties (equal capturedAt) keep the existing entry to avoid flapping.
func upsertLatestMeta(_ meta: SessionMeta, into latest: inout [String: SessionMeta]) {
    if let existing = latest[meta.sessionId], existing.capturedAt >= meta.capturedAt {
        return
    }
    latest[meta.sessionId] = meta
}
