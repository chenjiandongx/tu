import Foundation
import Testing
@testable import tu

// Locks in two invariants of refreshLocal: error-message mapping for
// DecodingError/CocoaError, and per-provider isolation (one throwing provider
// does not abort its siblings or skip the final rebuilds).

private final class ThrowingMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true
    private let error: Error

    init(agent: Agent, error: Error) {
        self.agent = agent
        self.error = error
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        // Fixed mtime (not Date.now) so test runs are reproducible across CI ticks.
        [(path: "/mock.jsonl", mtime: 1_700_000_000)]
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
        // Fixed mtime (not Date.now) so test runs are reproducible across CI ticks.
        [(path: "/mock.jsonl", mtime: 1_700_000_000)]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        messages
    }
}

// Files-on-disk view returns empty, simulating a user-deleted session file.
private final class EmptyFileProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent
    let isAvailable: Bool = true

    init(agent: Agent) {
        self.agent = agent
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] { [] }
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] { [] }
}

@Test @MainActor func testRefreshLocalMapsDecodingErrorToFriendlyMessage() async throws {
    let error = DecodingError.typeMismatch(
        String.self,
        .init(codingPath: [], debugDescription: "test")
    )
    let provider = ThrowingMockProvider(agent: .claudeCode, error: error)
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Failed to parse ClaudeCode logs")
}

@Test @MainActor func testRefreshLocalMapsCocoaErrorToFriendlyMessage() async throws {
    let provider = ThrowingMockProvider(agent: .codex, error: CocoaError(.fileReadNoSuchFile))
    let vm = WallViewModel(providers: [provider], cache: CacheStore(dbPath: ":memory:"))
    await vm.refreshLocal()
    #expect(vm.errorMessage == "Could not read Codex log files")
}

@Test @MainActor func testRefreshLocalContinuesOnProviderFailure() async throws {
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

// Pins the invariant: upstream session retention must not erase historical usage
// already parsed into tu's cache.
@Test @MainActor func testRefreshLocalRetainsUsageForDeletedFiles() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let historicalDate = daysAgo(90)
    let msg = AssistantMessage(
        agent: .claudeCode,
        date: historicalDate,
        hour: 9,
        sessionId: "s1",
        projectPath: "/p",
        model: "m1",
        inputTokens: 100,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: "del-1",
        filePath: "/deleted.jsonl",
        timestamp: 0
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/deleted.jsonl", mtime: 1000)],
        deletedFiles: [],
        newMessages: [msg],
        agent: .claudeCode,
        fullReplace: true
    )

    let vm = WallViewModel(providers: [EmptyFileProvider(agent: .claudeCode)], cache: cache)
    await vm.refreshLocal()

    let day = vm.wallData?.days.first { $0.date == historicalDate }
    #expect(day?.usage.inputTokens == 100)
    #expect(cache.modelUsage(agent: .claudeCode, dateRange: nil).first?.inputTokens == 100)
}
