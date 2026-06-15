import Foundation

protocol AgentProvider: Sendable {
    var agent: Agent { get }
    var isAvailable: Bool { get }
    func enumerateFiles() -> [(path: String, mtime: Int)]
    func enumerateActiveFiles() -> [(path: String, mtime: Int)]
    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage]
    var supportsIncremental: Bool { get }
    func parseIncremental(since: Int) throws -> [AssistantMessage]
}

extension AgentProvider {
    var supportsIncremental: Bool { false }
    func parseIncremental(since: Int) throws -> [AssistantMessage] { [] }

    // Default: treat the full enumeration as active. Providers with an inactive
    // surface (Codex archived_sessions) override to exclude files that should
    // never light up the "agent working" indicator.
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] { enumerateFiles() }

    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool {
        let files = enumerateActiveFiles()
        return ActiveSessionDetector.isWorking(files: files, now: now, threshold: threshold)
    }
}
