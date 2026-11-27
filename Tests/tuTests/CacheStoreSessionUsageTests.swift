import Foundation
import Testing
@testable import tu

// Pins sessionUsage SQL behavior: project / agent / date-range filtering,
// duration math, multi-model merge with models ordered by first use, and
// PricingEngine integration per row.
//
// Drives CacheStore directly with AssistantMessage + SessionMeta fixtures
// (no provider stubs) so the SQL → Swift merge → PricingEngine path is
// exercised end-to-end against :memory:.

private func makeMessage(
    agent: Agent = .claudeCode,
    date: String = "2026-06-05",
    sessionId: String,
    projectPath: String,
    dedupKey: String,
    inputTokens: Int = 100,
    outputTokens: Int = 0,
    cacheCreationTokens: Int = 0,
    cacheReadTokens: Int = 0,
    model: String = "claude-sonnet-4",
    timestamp: Double
) -> AssistantMessage {
    AssistantMessage(
        agent: agent,
        date: date,
        hour: 0,
        sessionId: sessionId,
        projectPath: projectPath,
        model: model,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheCreationTokens: cacheCreationTokens,
        cacheReadTokens: cacheReadTokens,
        dedupKey: dedupKey,
        filePath: "/f",
        timestamp: timestamp
    )
}

@Test func testSessionUsageProjectFilterAlpha() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "alpha-1", projectPath: "/alpha", dedupKey: "a1",
                    inputTokens: 100, timestamp: 1000),
        makeMessage(sessionId: "alpha-2", projectPath: "/alpha", dedupKey: "a2",
                    inputTokens: 100, timestamp: 2000),
        makeMessage(sessionId: "beta-1", projectPath: "/beta", dedupKey: "b1",
                    inputTokens: 100, timestamp: 3000)
    ])
    cache.insertSessionMeta([
        SessionMeta(sessionId: "alpha-1", agent: .claudeCode, title: "fix auth", capturedAt: 1000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 2)
    // Sorted by startedAt descending: alpha-2 (2000), alpha-1 (1000)
    #expect(sessions[0].sessionId == "alpha-2")
    #expect(sessions[1].sessionId == "alpha-1")
    // Title attaches via LEFT JOIN; only alpha-1 has a session_meta row.
    #expect(sessions[0].title == nil)
    #expect(sessions[1].title == "fix auth")
}

@Test func testSessionUsageProjectFilterBeta() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(agent: .codex, date: "2026-06-05", sessionId: "beta-1",
                    projectPath: "/beta", dedupKey: "b1", timestamp: 3000)
    ])
    cache.insertSessionMeta([
        SessionMeta(sessionId: "beta-1", agent: .codex, title: "data pipeline", capturedAt: 3000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/beta")
    #expect(sessions.count == 1)
    #expect(sessions[0].title == "data pipeline")
}

@Test func testSessionUsageEmptySessionIdExcluded() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "real-1", projectPath: "/alpha", dedupKey: "r1", timestamp: 1000),
        makeMessage(sessionId: "", projectPath: "/alpha", dedupKey: "synthetic-1", timestamp: 2000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    #expect(sessions[0].sessionId == "real-1")
}

@Test func testSessionUsageAgentFilter() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(agent: .claudeCode, sessionId: "alpha-1", projectPath: "/alpha",
                    dedupKey: "a1", timestamp: 1000),
        makeMessage(agent: .codex, sessionId: "alpha-2", projectPath: "/alpha",
                    dedupKey: "a2", timestamp: 2000)
    ])

    let sessions = cache.sessionUsage(agent: .codex, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    #expect(sessions[0].agent == .codex)
    #expect(sessions[0].sessionId == "alpha-2")
}

@Test func testSessionUsageDateRangeFilter() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(date: "2026-06-01", sessionId: "old", projectPath: "/alpha",
                    dedupKey: "o1", timestamp: 1000),
        makeMessage(date: "2026-06-10", sessionId: "new", projectPath: "/alpha",
                    dedupKey: "n1", timestamp: 2000)
    ])

    let inWindow = cache.sessionUsage(
        agent: nil, dateRange: (start: "2026-06-05", end: "2026-06-15"),
        projectPath: "/alpha"
    )
    #expect(inWindow.count == 1)
    #expect(inWindow[0].sessionId == "new")
}

@Test func testSessionUsageDuration() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "dur-1", projectPath: "/alpha", dedupKey: "d1", timestamp: 1000),
        makeMessage(sessionId: "dur-1", projectPath: "/alpha", dedupKey: "d2", timestamp: 2500)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    // MIN(timestamp)=1000, MAX(timestamp)=2500 → duration 1500s.
    #expect(sessions[0].durationSeconds == 1500)
}

@Test func testSessionUsageMultiModelMergeKeepsFirstUsedAsPrimary() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        // Model B starts at t=1000, model A starts at t=2000 → primary is B (first used).
        makeMessage(sessionId: "multi-1", projectPath: "/alpha", dedupKey: "m1",
                    model: "claude-opus-4", timestamp: 1000),
        makeMessage(sessionId: "multi-1", projectPath: "/alpha", dedupKey: "m2",
                    model: "claude-sonnet-4", timestamp: 2000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    #expect(sessions[0].models.count == 2)
    #expect(sessions[0].isMultiModel == true)
    // Primary = first used within the session (earliest startedAt).
    #expect(sessions[0].models[0] == "claude-opus-4")
    #expect(sessions[0].models[1] == "claude-sonnet-4")
    // Tokens summed across both models.
    #expect(sessions[0].totalTokens == 200)
    #expect(sessions[0].inputTokens == 200)
}

@Test func testSessionUsageCostComputedPerRowThenSummed() async {
    let pricing: [String: ModelPricing] = [
        "claude-sonnet-4": ModelPricing(input: 3e-6, output: 1.5e-5, cacheCreation: 0, cacheRead: 0)
    ]
    await withPricing(pricing) {
        let cache = CacheStore(dbPath: ":memory:")
        cache.insertMessages([
            makeMessage(sessionId: "cost-1", projectPath: "/alpha", dedupKey: "c1",
                        inputTokens: 1000, outputTokens: 100, timestamp: 1000)
        ])

        let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
        #expect(sessions.count == 1)
        // expected = 1000 * 3e-6 + 100 * 1.5e-5 = 0.003 + 0.0015 = 0.0045 USD.
        #expect(abs(sessions[0].costUSD - 0.0045) < 1e-9)
    }
}

@Test func testSessionUsageEmptyTitleStringTreatedAsNil() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "blank-1", projectPath: "/alpha", dedupKey: "k1", timestamp: 1000)
    ])
    // Stale empty-string title in session_meta (defensive against older writes).
    cache.insertSessionMeta([
        SessionMeta(sessionId: "blank-1", agent: .claudeCode, title: "", capturedAt: 1000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    #expect(sessions[0].title == nil)
}

@Test func testSessionUsageDoesNotMergeSameSessionIdAcrossAgents() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(agent: .claudeCode, sessionId: "shared", projectPath: "/alpha",
                    dedupKey: "claude-shared", inputTokens: 100, timestamp: 1000),
        makeMessage(agent: .codex, sessionId: "shared", projectPath: "/alpha",
                    dedupKey: "codex-shared", inputTokens: 200, timestamp: 2000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")

    #expect(sessions.count == 2)
    #expect(Set(sessions.map(\.agent)) == Set([.claudeCode, .codex]))
    #expect(Set(sessions.map(\.sessionId)) == ["shared"])
    #expect(Set(sessions.map(\.id)).count == 2)
}

@Test func testInsertSessionMetaKeepsNewestCapturedAt() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        makeMessage(sessionId: "s1", projectPath: "/alpha", dedupKey: "s1",
                    timestamp: 1000)
    ])

    cache.insertSessionMeta([
        SessionMeta(sessionId: "s1", agent: .claudeCode, title: "new title", capturedAt: 2000)
    ])
    cache.insertSessionMeta([
        SessionMeta(sessionId: "s1", agent: .claudeCode, title: "old title", capturedAt: 1000)
    ])

    let sessions = cache.sessionUsage(agent: nil, dateRange: nil, projectPath: "/alpha")
    #expect(sessions.count == 1)
    #expect(sessions[0].title == "new title")
}
