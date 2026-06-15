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

    // Override to exclude files whose mtime does not reflect user activity
    // (e.g. archive move targets whose mtime bumps to the rename time).
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] { enumerateFiles() }

    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool {
        let files = enumerateActiveFiles()
        return ActiveSessionDetector.isWorking(files: files, now: now, threshold: threshold)
    }
}
