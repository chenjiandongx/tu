import Foundation
import Testing
@testable import tu

// Locks the behavior of projectUsage/modelUsage after the helper extraction
// in Plan 1 Phase 2. If the bind/WHERE-clause refactor accidentally changes
// SQL semantics, these assertions catch it.
@Test func testProjectUsageNoFilter() {
    let cache = seedReadsFixture()
    let projects = cache.projectUsage(agent: nil, dateRange: nil)
    #expect(projects.count == 2)
    #expect(projects[0].projectPath == "/alpha")  // 250 tokens vs /beta's 60
    #expect(projects[0].totalTokens == 250)
    #expect(projects[1].projectPath == "/beta")
    #expect(projects[1].totalTokens == 60)
}

@Test func testProjectUsageAgentFilter() {
    let cache = seedReadsFixture()
    let projects = cache.projectUsage(agent: .claudeCode, dateRange: nil)
    // ClaudeCode contributed 100 on 06-01 + 100 on 06-02 to /alpha, plus 60 to /beta.
    #expect(projects.count == 2)
    #expect(projects[0].projectPath == "/alpha")
    #expect(projects[0].totalTokens == 200)
    #expect(projects[1].projectPath == "/beta")
    #expect(projects[1].totalTokens == 60)
}

@Test func testProjectUsageDateRangeFilter() {
    let cache = seedReadsFixture()
    // Window covers only 2026-06-01; /alpha had 150 tokens that day, /beta had 0.
    let window = (start: "2026-06-01", end: "2026-06-01")
    let projects = cache.projectUsage(agent: nil, dateRange: window)
    #expect(projects.count == 1)
    #expect(projects[0].projectPath == "/alpha")
    #expect(projects[0].totalTokens == 150)
}

@Test func testProjectUsageAgentAndDateRangeFilter() {
    let cache = seedReadsFixture()
    // ClaudeCode on 2026-06-01: 100 tokens to /alpha.
    let window = (start: "2026-06-01", end: "2026-06-01")
    let projects = cache.projectUsage(agent: .claudeCode, dateRange: window)
    #expect(projects.count == 1)
    #expect(projects[0].projectPath == "/alpha")
    #expect(projects[0].totalTokens == 100)
}

@Test func testModelUsageNoFilter() {
    let cache = seedReadsFixture()
    let models = cache.modelUsage(agent: nil, dateRange: nil)
    #expect(models.count == 2)
    #expect(models[0].model == "sonnet")  // 250 tokens vs opus's 60
    #expect(models[0].totalTokens == 250)
    #expect(models[1].model == "opus")
    #expect(models[1].totalTokens == 60)
}

@Test func testModelUsageAgentFilter() {
    let cache = seedReadsFixture()
    let models = cache.modelUsage(agent: .codex, dateRange: nil)
    // Codex only used sonnet, 50 tokens (one message on 06-01).
    #expect(models.count == 1)
    #expect(models[0].model == "sonnet")
    #expect(models[0].totalTokens == 50)
}

@Test func testModelUsageDateRangeFilter() {
    let cache = seedReadsFixture()
    let window = (start: "2026-06-02", end: "2026-06-30")
    let models = cache.modelUsage(agent: nil, dateRange: window)
    // Only 2026-06-02 row: ClaudeCode→/alpha sonnet 100, ClaudeCode→/beta opus 60.
    #expect(models.count == 2)
    #expect(models[0].model == "sonnet")
    #expect(models[0].totalTokens == 100)
    #expect(models[1].model == "opus")
    #expect(models[1].totalTokens == 60)
}

// Seeds a known-good fixture spanning two agents, two projects, two models, and two dates:
//   2026-06-01: ClaudeCode→/alpha sonnet 100, Codex→/alpha sonnet 50
//   2026-06-02: ClaudeCode→/alpha sonnet 100, ClaudeCode→/beta opus  60
// Totals: /alpha=250 sonnet=250, /beta=60 opus=60.
private func seedReadsFixture() -> CacheStore {
    let cache = CacheStore(dbPath: ":memory:")
    let msgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-01", hour: 9, sessionId: "s1", projectPath: "/alpha", model: "sonnet",
            inputTokens: 100, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .codex, date: "2026-06-01", hour: 10, sessionId: "s2", projectPath: "/alpha", model: "sonnet",
            inputTokens: 50, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d2", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-02", hour: 11, sessionId: "s3", projectPath: "/alpha", model: "sonnet",
            inputTokens: 100, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d3", filePath: "/f3", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-02", hour: 12, sessionId: "s4", projectPath: "/beta", model: "opus",
            inputTokens: 60, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d4", filePath: "/f4", timestamp: 0
        )
    ]
    cache.insertMessages(msgs)
    cache.rebuildAggregates(agent: .claudeCode)
    cache.rebuildAggregates(agent: .codex)
    return cache
}
