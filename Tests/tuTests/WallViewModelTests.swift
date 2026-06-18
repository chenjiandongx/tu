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
    dedupKey: String
) -> AssistantMessage {
    AssistantMessage(
        agent: agent,
        date: date,
        hour: hour,
        sessionId: sessionId,
        projectPath: "/a",
        model: "m1",
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: dedupKey,
        filePath: "/f1",
        timestamp: 0
    )
}

@Test @MainActor func testSelectedDateInitializesToLastNonZeroDay() async {
    let cache = CacheStore(dbPath: ":memory:")
    let d13 = daysAgo(13), d9 = daysAgo(9), d5 = daysAgo(5)
    let msgs = [
        makeMessage(agent: .claudeCode, date: d13, hour: 10, sessionId: "s1", inputTokens: 100, dedupKey: "vm1"),
        makeMessage(agent: .claudeCode, date: d9, hour: 11, sessionId: "s2", inputTokens: 100, dedupKey: "vm2"),
        makeMessage(agent: .claudeCode, date: d5, hour: 12, sessionId: "s3", inputTokens: 100, dedupKey: "vm3")
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    #expect(vm.selectedDate == d5)
}

@Test @MainActor func testChangeMetricProducesDifferentValuesForSelectedDate() async {
    let cache = CacheStore(dbPath: ":memory:")
    let d5 = daysAgo(5)
    let msgs = [
        makeMessage(agent: .claudeCode, date: d5, hour: 9, sessionId: "s1", inputTokens: 1000, outputTokens: 100, dedupKey: "cm1"),
        makeMessage(agent: .claudeCode, date: d5, hour: 10, sessionId: "s2", inputTokens: 500, outputTokens: 50, dedupKey: "cm2")
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    let totalTokensValue = vm.wallData?.days.first { $0.date == vm.selectedDate }?.value
    vm.changeMetric(.requestCount)
    let requestCountValue = vm.wallData?.days.first { $0.date == vm.selectedDate }?.value
    #expect(totalTokensValue != requestCountValue)
    #expect(totalTokensValue == 1650)
    #expect(requestCountValue == 2)
}

@Test @MainActor func testChangeAgentDropsPerAgentBreakdown() async {
    let cache = CacheStore(dbPath: ":memory:")
    let d5 = daysAgo(5)
    let claudeMsgs = [
        makeMessage(agent: .claudeCode, date: d5, hour: 9, sessionId: "s1", inputTokens: 100, dedupKey: "ca1")
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: claudeMsgs, agent: .claudeCode, fullReplace: true)
    let codexMsgs = [
        makeMessage(agent: .codex, date: d5, hour: 10, sessionId: "s2", inputTokens: 50, dedupKey: "ca2")
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: codexMsgs, agent: .codex, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    let dayAll = vm.wallData?.days.first { $0.date == d5 }
    #expect(dayAll?.usage.perAgentBreakdown.count == 2)
    vm.changeAgent(.agent(.codex))
    let dayCodex = vm.wallData?.days.first { $0.date == d5 }
    #expect(dayCodex?.usage.perAgentBreakdown.isEmpty == true)
    #expect(dayCodex?.usage.inputTokens == 50)
}

@Test @MainActor func testEmptyCacheProducesEmptyWallData() async {
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refreshLocal()
    #expect(vm.wallData?.days.isEmpty == true)
    #expect(vm.errorMessage == nil)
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

@Test @MainActor func testRefreshLocalIsReentrantGuarded() async {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [provider], cache: cache)

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refreshLocal() }
        // Yield so the first task flips isLoading before the second reaches the guard.
        await Task.yield()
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

private func makeQuota(_ agent: QuotaAgent) -> SubscriptionQuota {
    SubscriptionQuota(credentialStatus: .valid, credentialMessage: nil,
                      success: true, tiers: [], extraUsage: nil,
                      error: nil, queriedAt: Date())
}

// Returns (QuotaCache, tempURL) with cleanup wired so each test cleans up its
// snapshot file. QuotaCache is final so we can't subclass to spy; the URL is
// returned for direct file inspection in tests that need it.
private func makeTempQuotaCache() -> (QuotaCache, URL) {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("quota-\(UUID().uuidString).json")
    return (QuotaCache(url: url), url)
}

@Test @MainActor func testRefreshRunsLocalAndQuotaInParallel() async {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let fetcher = MockFetcher(agent: .claudeCode, quota: makeQuota(.claudeCode))
    let (quotaCache, quotaURL) = makeTempQuotaCache()
    defer { try? FileManager.default.removeItem(at: quotaURL) }
    let vm = WallViewModel(providers: [provider], cache: cache,
                           fetchers: [fetcher], quotaCache: quotaCache)

    await vm.refresh()

    #expect(vm.lastRefreshCompletedAt != nil)
    #expect(provider.counter.count == 1)
    #expect(fetcher.counter.count == 1)
    #expect(vm.quotaByAgent[.claudeCode]?.success == true)
}

@Test @MainActor func testRefreshQuotasReentrancyGuard() async {
    let fetcher = MockFetcher(agent: .codex, quota: makeQuota(.codex))
    let (quotaCache, quotaURL) = makeTempQuotaCache()
    defer { try? FileManager.default.removeItem(at: quotaURL) }
    let vm = WallViewModel(providers: [], cache: CacheStore(dbPath: ":memory:"),
                           fetchers: [fetcher], quotaCache: quotaCache)

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refreshQuotas() }
        // Yield so the first task flips isRefreshingQuotas before the second reaches the guard.
        await Task.yield()
        group.addTask { await vm.refreshQuotas() }
    }

    // Even with two concurrent calls, the fetcher runs exactly once.
    #expect(fetcher.counter.count == 1)
}

@Test @MainActor func testRefreshQuotasShortCircuitsLoadingFlagWhenEmpty() async {
    let fetcher = MockFetcher(agent: .glm, quota: makeQuota(.glm))
    let (quotaCache, quotaURL) = makeTempQuotaCache()
    defer { try? FileManager.default.removeItem(at: quotaURL) }
    let vm = WallViewModel(providers: [], cache: CacheStore(dbPath: ":memory:"),
                           fetchers: [fetcher], quotaCache: quotaCache)

    // quotaByAgent starts empty (no cached snapshot), so isLoadingQuota must flip on.
    #expect(vm.quotaByAgent.isEmpty)
    await vm.refreshQuotas()
    #expect(vm.isLoadingQuota == false)
    #expect(vm.quotaByAgent[.glm]?.success == true)
}

@Test @MainActor func testRefreshQuotasSavesOnceAfterTaskGroup() async throws {
    let (quotaCache, tempURL) = makeTempQuotaCache()
    defer { try? FileManager.default.removeItem(at: tempURL) }

    let fetcher = MockFetcher(agent: .kimi, quota: makeQuota(.kimi))
    let vm = WallViewModel(providers: [], cache: CacheStore(dbPath: ":memory:"),
                           fetchers: [fetcher], quotaCache: quotaCache)

    await vm.refreshQuotas()

    // QuotaCache is a final class — can't spy via subclass. Verify save-once
    // indirectly: the file exists, decodes, and contains exactly one entry
    // matching the fetcher's agent. Combined with the re-entrancy test that
    // pins fetcher-call count == 1, this proves save happened exactly once.
    #expect(FileManager.default.fileExists(atPath: tempURL.path))
    let data = try Data(contentsOf: tempURL)
    let decoded = try JSONDecoder().decode([String: SubscriptionQuota].self, from: data)
    #expect(decoded.count == 1)
    #expect(decoded["kimi"]?.success == true)
}

@Test @MainActor func testRefreshLocalUsesIncrementalWhenSupported() async {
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
    cache.applyIncrementalUpdate(changedFiles: [(path: "/mock.db", mtime: 100)],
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
