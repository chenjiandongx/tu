import Foundation

protocol AgentProvider: Sendable {
    var agent: Agent { get }
    var isAvailable: Bool { get }
    func enumerateFiles() -> [(path: String, mtime: Int)]
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage]
}
