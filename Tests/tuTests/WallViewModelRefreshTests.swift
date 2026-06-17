import Foundation
import Testing
@testable import tu

// Drives refreshLocal with providers that deliberately throw, to lock in two
// properties: (1) the user-facing error message maps DecodingError/CocoaError
// to "Failed to parse X logs" / "Could not read X log files", and (2) a
// failing provider no longer aborts its siblings — the loop continues and the
// rebuilds at the bottom of refreshLocal always run.

private final class ThrowingMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true
    private let error: Error

    init(agent: Agent, error: Error) {
        self.agent = agent
        self.error = error
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock.jsonl", mtime: Int(Date.now.timeIntervalSince1970))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        throw error
    }
}

private final class StubProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true
    private let messages: [AssistantMessage]

    init(agent: Agent, messages: [AssistantMessage]) {
        self.agent = agent
        self.messages = messages
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock.jsonl", mtime: Int(Date.now.timeIntervalSince1970))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        messages
    }
}

@Test @MainActor func testRefreshLocalMapsDecodingErrorToFriendlyMessage() async {
    let error = DecodingError.typeMismatch(
        String.self,
        .init(codingPath: [], debugDescription: "test")
    )
    let provider = ThrowingMockProvider(agent: .claudeCode, error: error)
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Failed to parse ClaudeCode logs")
}

@Test @MainActor func testRefreshLocalMapsCocoaErrorToFriendlyMessage() async {
    let provider = ThrowingMockProvider(agent: .codex, error: CocoaError(.fileReadNoSuchFile))
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Could not read Codex log files")
}

@Test @MainActor func testRefreshLocalContinuesOnProviderFailure() async {
    // Claude throws; Codex succeeds. Codex's data should still reach wallData
    // (the bug fix — previously the outer do/catch aborted the loop on first
    // throw and skipped rebuildWallData/rebuildTabData entirely).
    let today = daysAgo(0)
    let codexMsg = AssistantMessage(
        agent: .codex,
        date: today,
        hour: 9,
        sessionId: "s1",
        projectPath: "/p",
        model: "gpt-5",
        inputTokens: 100,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: "codex-1",
        filePath: "/f",
        timestamp: 0
    )
    let claude = ThrowingMockProvider(
        agent: .claudeCode,
        error: DecodingError.typeMismatch(String.self, .init(codingPath: [], debugDescription: "test"))
    )
    let codex = StubProvider(agent: .codex, messages: [codexMsg])
    let vm = WallViewModel(providers: [claude, codex], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()

    #expect(vm.errorMessage == "Failed to parse ClaudeCode logs")
    let codexDay = vm.wallData?.days.first { $0.date == today }
    #expect(codexDay != nil)
    #expect(codexDay?.usage.inputTokens == 100)
}
