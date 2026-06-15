import Foundation
import Testing
@testable import tu

private let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

private func daysAgo(_ n: Int) -> String {
    let cal = Calendar(identifier: .gregorian)
    let d = cal.date(byAdding: .day, value: -n, to: Date.now)!
    return dateFormatter.string(from: d)
}

private func makeMessage(
    agent: Agent,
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
        makeMessage(agent: .claudeCode, date: d5, hour: 12, sessionId: "s3", inputTokens: 100, dedupKey: "vm3"),
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refresh()
    #expect(vm.selectedDate == d5)
}

@Test @MainActor func testChangeMetricProducesDifferentValuesForSelectedDate() async {
    let cache = CacheStore(dbPath: ":memory:")
    let d5 = daysAgo(5)
    let msgs = [
        makeMessage(agent: .claudeCode, date: d5, hour: 9, sessionId: "s1", inputTokens: 1000, outputTokens: 100, dedupKey: "cm1"),
        makeMessage(agent: .claudeCode, date: d5, hour: 10, sessionId: "s2", inputTokens: 500, outputTokens: 50, dedupKey: "cm2"),
    ]
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    let vm = WallViewModel(providers: [], cache: cache)
    await vm.refresh()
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
    await vm.refresh()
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
    await vm.refresh()
    #expect(vm.wallData?.days.isEmpty == true)
    #expect(vm.errorMessage == nil)
}

private actor ParseCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}

private final class CountingMockProvider: AgentProvider, @unchecked Sendable {
    let agent: Agent = .claudeCode
    let isAvailable: Bool = true
    let counter = ParseCounter()

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        [(path: "/mock.jsonl", mtime: Int(Date.now.timeIntervalSince1970))]
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        await counter.increment()
        try await Task.sleep(for: .milliseconds(100))
        return []
    }
}

@Test @MainActor func testRefreshIsReentrantGuarded() async {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [provider], cache: cache)

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refresh() }
        group.addTask { await vm.refresh() }
    }

    #expect(await provider.counter.count == 1)
}

@Test @MainActor func testForceRefreshRebuildsWhenRefreshInFlight() async {
    let provider = CountingMockProvider()
    let cache = CacheStore(dbPath: ":memory:")
    let vm = WallViewModel(providers: [provider], cache: cache)

    await withTaskGroup(of: Void.self) { group in
        group.addTask { await vm.refresh() }
        // Wait long enough that the first refresh is mid-parseFiles, then queue
        // a force-refresh. The isLoading guard makes the inner refresh() early-
        // return; the pendingFullRebuild flag must drive a second full cycle.
        try? await Task.sleep(for: .milliseconds(50))
        group.addTask { await vm.forceRefresh() }
    }

    #expect(await provider.counter.count == 2)
}
