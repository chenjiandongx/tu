import Foundation

protocol AgentProvider: Sendable {
    var agent: Agent { get }
    var isAvailable: Bool { get }
    func enumerateFiles() -> [(path: String, mtime: Int)]
    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage]
    var supportsIncremental: Bool { get }
    func parseIncremental(since: Int) throws -> [AssistantMessage]
}

extension AgentProvider {
    var supportsIncremental: Bool { false }
    func parseIncremental(since: Int) throws -> [AssistantMessage] { [] }

    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool {
        let files = enumerateFiles()
        return ActiveSessionDetector.isWorking(files: files, now: now, threshold: threshold)
    }
}
