import Foundation
import Testing
import os
@testable import tu

private func makeMessage(
    agent: Agent = .claudeCode,
    date: String,
    hour: Int,
    sessionId: String,
    inputTokens: Int,
    outputTokens: Int = 0,
    model: String = "m1",
    dedupKey: String
) -> AssistantMessage {
    AssistantMessage(
        agent: agent,
        date: date,
        hour: hour,
        sessionId: sessionId,
        projectPath: "/a",
        model: model,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: dedupKey,
        filePath: "/f1",
        timestamp: 0
    )
}

@Test @MainActor func testSelectedDateInitializesToLastNonZeroDay() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let d13 = daysAgo(13), d9 = daysAgo(9), d5 = daysAgo(5)
    let msgs = [
        makeMessage(agent: .claudeCode, date: d13, hour: 10, sessionId: "s1", inputTokens: 100, dedupKey: "vm1"),
        makeMessage(agent: .claudeCode, date: d9, hour: 11, sessionId: "s2", inputTokens: 100, dedupKey: "vm2"),
        makeMessage(agent: .claudeCode, date: d5, hour: 12, sessionId: "s3", inputTokens: 100, dedupKey: "vm3")
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    #expect(vm.selectedDate == d5)
}

@Test @MainActor func testChangeMetricProducesDifferentValuesForSelectedDate() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let d5 = daysAgo(5)
    let msgs = [
        makeMessage(agent: .claudeCode, date: d5, hour: 9, sessionId: "s1", inputTokens: 1000, outputTokens: 100, dedupKey: "cm1"),
        makeMessage(agent: .claudeCode, date: d5, hour: 10, sessionId: "s2", inputTokens: 500, outputTokens: 50, dedupKey: "cm2")
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    let totalTokensValue = vm.wallData?.days.first { $0.date == vm.selectedDate }?.value
    vm.changeMetric(.requestCount)
    let requestCountValue = vm.wallData?.days.first { $0.date == vm.selectedDate }?.value
    #expect(totalTokensValue != requestCountValue)
    #expect(totalTokensValue == 1650)
    #expect(requestCountValue == 2)
}

@Test @MainActor func testChangeAgentDropsPerAgentBreakdown() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let d5 = daysAgo(5)
    let claudeMsgs = [
        makeMessage(agent: .claudeCode, date: d5, hour: 9, sessionId: "s1", inputTokens: 100, dedupKey: "ca1")
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: claudeMsgs, agent: .claudeCode, fullReplace: true)
    let codexMsgs = [
        makeMessage(agent: .codex, date: d5, hour: 10, sessionId: "s2", inputTokens: 50, dedupKey: "ca2")
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: codexMsgs, agent: .codex, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    let dayAll = vm.wallData?.days.first { $0.date == d5 }
    #expect(dayAll?.usage.perAgentBreakdown.count == 2)
    vm.changeAgent(.agent(.codex))
    let dayCodex = vm.wallData?.days.first { $0.date == d5 }
    #expect(dayCodex?.usage.perAgentBreakdown.isEmpty == true)
    #expect(dayCodex?.usage.inputTokens == 50)
}

@Test @MainActor func testSelectedDayModelUsageFollowsDateAndAgent() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let d4 = daysAgo(4), d5 = daysAgo(5)
    let claudeMessages = [
        makeMessage(
            agent: .claudeCode, date: d5, hour: 9, sessionId: "sdm-s1",
            inputTokens: 100, model: "sonnet", dedupKey: "sdm-1"
        ),
        makeMessage(
            agent: .claudeCode, date: d5, hour: 10, sessionId: "sdm-s2",
            inputTokens: 200, model: "opus", dedupKey: "sdm-2"
        ),
        makeMessage(
            agent: .claudeCode, date: d4, hour: 11, sessionId: "sdm-s3",
            inputTokens: 20, model: "opus", dedupKey: "sdm-3"
        )
    ]
    try cache.applyIncrementalUpdate(
        changedFiles: [], deletedFiles: [], newMessages: claudeMessages,
        agent: .claudeCode, fullReplace: true
    )
    let codexMessages = [
        makeMessage(
            agent: .codex, date: d5, hour: 12, sessionId: "sdm-s4",
            inputTokens: 300, model: "sonnet", dedupKey: "sdm-4"
        )
    ]
    try cache.applyIncrementalUpdate(
        changedFiles: [], deletedFiles: [], newMessages: codexMessages,
        agent: .codex, fullReplace: true
    )

    let vm = WallViewModel(providers: [], cache: cache, fetchers: [])
    await vm.refreshLocal()
    vm.selectDate(d5)
    #expect(vm.selectedDate == d5)
    #expect(vm.selectedDayModelUsage.count == 2)
    #expect(vm.selectedDayModelUsage[.claudeCode]?.map(\.model) == ["opus", "sonnet"])
    #expect(vm.selectedDayModelUsage[.claudeCode]?.first?.totalTokens == 200)
    #expect(vm.selectedDayModelUsage[.codex]?.first?.model == "sonnet")
    #expect(vm.selectedDayModelUsage[.codex]?.first?.totalTokens == 300)
    #expect(vm.selectedDayModelUsage[.codex]?.first?.requestCount == 1)

    vm.selectDate(d4)
    #expect(vm.selectedDayModelUsage.count == 1)
    #expect(vm.selectedDayModelUsage[.claudeCode]?.first?.model == "opus")
    #expect(vm.selectedDayModelUsage[.claudeCode]?.first?.totalTokens == 20)
    #expect(vm.selectedDayModelUsage[.codex] == nil)

    vm.selectDate(d5)
    vm.changeAgent(.agent(.codex))
    #expect(vm.selectedDayModelUsage.count == 1)
    #expect(vm.selectedDayModelUsage[.codex]?.first?.totalTokens == 300)
    #expect(vm.selectedDayModelUsage[.claudeCode] == nil)

    vm.selectDate(nil)
    #expect(vm.selectedDayModelUsage.isEmpty)
}

private final class CountingMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent = .claudeCode
    let isAvailable: Bool = true
    let counter = LockCounter()

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock.jsonl", mtime: Int(Date.now.timeIntervalSince1970))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        counter.increment()
        try await Task.sleep(for: .milliseconds(100))
        return []
    }
}

@Test @MainActor func testRefreshLocalIsReentrantGuarded() async throws {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [provider], cache: cache)

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refreshLocal() }
        // refreshLocal flips isLoading synchronously at the top, before any await.
        // Poll until that has happened so the second task deterministically hits
        // the guard. Task.yield alone isn't enough — it doesn't guarantee the
        // first task has run far enough to set the flag.
        while !vm.isLoading {
            await Task.yield()
        }
        group.addTask { await vm.refreshLocal() }
    }

    #expect(provider.counter.count == 1)
}

// MARK: - refresh() + refreshQuotas() coverage

// Lock-based counter usable from both sync (parseIncremental) and async
// (parseFiles / fetch) paths. OSAllocatedUnfairLock is much cheaper than an
// actor for a one-int field and avoids the await ceremony at call sites.
private final class LockCounter: @unchecked Sendable {
    private let value = OSAllocatedUnfairLock(initialState: 0)
    var count: Int { value.withLock { $0 } }
    var isEmpty: Bool { value.withLock { $0 == 0 } }
    func increment() { value.withLock { $0 += 1 } }
}

private final class MockFetcher: QuotaFetcher, @unchecked Sendable {
    let agent: QuotaAgent
    let quota: SubscriptionQuota
    let counter = LockCounter()
    init(agent: QuotaAgent, quota: SubscriptionQuota) {
        self.agent = agent
        self.quota = quota
    }
    func fetch() async -> SubscriptionQuota {
        counter.increment()
        // Park briefly so concurrent refreshQuotas() callers reliably hit the
        // isRefreshingQuotas guard while the first call is still in flight —
        // Task.yield() alone isn't a deterministic suspension point on MainActor.
        try? await Task.sleep(for: .milliseconds(5))
        return quota
    }
}

private final class IncrementalMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent = .openCode
    let isAvailable: Bool = true
    let supportsIncremental: Bool = true
    let parseFilesCounter = LockCounter()
    let parseIncrementalCounter = LockCounter()
    private let lastSince = OSAllocatedUnfairLock(initialState: 0)
    var lastSinceValue: Int { lastSince.withLock { $0 } }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock.db", mtime: Int(Date.now.timeIntervalSince1970))]
    }
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] { enumerateFiles() }
    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool { false }
    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        parseFilesCounter.increment()
        return []
    }
    func parseIncremental(since: Int) throws -> [AssistantMessage] {
        parseIncrementalCounter.increment()
        lastSince.withLock { $0 = since }
        return []
    }
}

private final class MetadataOnlyMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent = .codex
    let isAvailable: Bool = true
    let metaCounter = LockCounter()

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock-session.jsonl", mtime: 100)]
    }

    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock-session-index.jsonl", mtime: 200)]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        []
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        metaCounter.increment()
        return [
            SessionMeta(sessionId: "s1", agent: .codex, title: "fresh title", capturedAt: 200)
        ]
    }
}

private func makeQuota(_ agent: QuotaAgent) -> SubscriptionQuota {
    SubscriptionQuota(credentialStatus: .valid, credentialMessage: nil,
                      success: true, tiers: [], extraUsage: nil,
                      error: nil, queriedAt: Date())
}

@Test @MainActor func testRefreshRunsLocalAndQuotaInParallel() async throws {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let fetcher = MockFetcher(agent: .claudeCode, quota: makeQuota(.claudeCode))
    let vm = WallViewModel(providers: [provider], cache: cache,
                           fetchers: [fetcher])

    await vm.refresh()

    #expect(vm.lastRefreshCompletedAt != nil)
    #expect(provider.counter.count == 1)
    #expect(fetcher.counter.count == 1)
    #expect(vm.quotaByAgent[.claudeCode]?.success == true)
}

@Test @MainActor func testRefreshQuotasReentrancyGuard() async throws {
    let fetcher = MockFetcher(agent: .codex, quota: makeQuota(.codex))
    let vm = WallViewModel(providers: [], cache: CacheStore(dbPath: ":memory:"),
                           fetchers: [fetcher])

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refreshQuotas() }
        // refreshQuotas flips isRefreshingQuotas synchronously at the top, before
        // any await. Poll until that has happened so the second task deterministically
        // hits the guard. Task.yield alone isn't enough — it doesn't guarantee the
        // first task has run far enough to set the flag.
        while !vm.isRefreshingQuotas {
            await Task.yield()
        }
        group.addTask { await vm.refreshQuotas() }
    }

    // Even with two concurrent calls, the fetcher runs exactly once.
    #expect(fetcher.counter.count == 1)
}

@Test @MainActor func testRefreshQuotasShortCircuitsLoadingFlagWhenEmpty() async throws {
    let fetcher = MockFetcher(agent: .glm, quota: makeQuota(.glm))
    let vm = WallViewModel(providers: [], cache: CacheStore(dbPath: ":memory:"),
                           fetchers: [fetcher])

    // quotaByAgent starts empty (no cached snapshot), so isLoadingQuota must flip on.
    #expect(vm.quotaByAgent.isEmpty)
    await vm.refreshQuotas()
    #expect(vm.isLoadingQuota == false)
    #expect(vm.quotaByAgent[.glm]?.success == true)
}

@Test @MainActor func testRefreshLocalUsesIncrementalWhenSupported() async throws {
    let provider = IncrementalMockProvider()
    let cache = CacheStore(dbPath: ":memory:")

    // Seed scan log via a first full-replace update so lastScanTime is set.
    // Subsequent refreshLocal sees supportsIncremental=true + lastScanTime!=nil
    // and dispatches to parseIncremental instead of parseFiles.
    let seedMsg = AssistantMessage(
        agent: .openCode, date: "2026-06-05", hour: 10, sessionId: "s1",
        projectPath: "/a", model: "m1",
        inputTokens: 100, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "seed1", filePath: "/mock.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(changedFiles: [(path: "/mock.db", mtime: 100)],
                                     deletedFiles: [], newMessages: [seedMsg],
                                     agent: .openCode, fullReplace: true)

    let vm = WallViewModel(providers: [provider], cache: cache)
    await vm.refreshLocal()

    #expect(provider.parseIncrementalCounter.count == 1)
    #expect(provider.parseFilesCounter.isEmpty)
    // The `since` value passed to parseIncremental must be the cache's
    // lastScanTime for the agent — greater than the seed mtime of 100 and
    // non-zero. Pins that the dispatch is real, not a default-arg fallback.
    #expect(provider.lastSinceValue > 100)
}

@Test @MainActor func testRefreshLocalUpdatesSessionMetaWhenOnlyMetadataFileChanges() async throws {
    let provider = MetadataOnlyMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let seedMsg = AssistantMessage(
        agent: .codex, date: "2026-06-05", hour: 10, sessionId: "s1",
        projectPath: "/alpha", model: "gpt-5",
        inputTokens: 100, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "seed1", filePath: "/mock-session.jsonl", timestamp: 1000
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/mock-session.jsonl", mtime: 100)],
        deletedFiles: [],
        newMessages: [seedMsg],
        agent: .codex,
        fullReplace: true
    )

    let vm = WallViewModel(providers: [provider], cache: cache)
    await vm.refreshLocal()

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(provider.metaCounter.count == 1)
    #expect(sessions.count == 1)
    #expect(sessions[0].title == "fresh title")

    await vm.refreshLocal()
    #expect(provider.metaCounter.count == 1)
}
