import Foundation
import Testing
import SQLite3
@testable import tu

// swiftlint:disable file_length

private let cacheStoreFixturePricing: [String: ModelPricing] = [
    "claude-sonnet-4": ModelPricing(input: 3e-6, output: 1.5e-5, cacheCreation: 0, cacheRead: 0),
    "claude-opus-4": ModelPricing(input: 1.5e-5, output: 7.5e-5, cacheCreation: 0, cacheRead: 0),
    "gpt-4.1": ModelPricing(input: 2e-6, output: 8e-6, cacheCreation: 0, cacheRead: 0)
]

@Test func testCacheStoreMergeAndGet() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let msgs1 = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s2", projectPath: "/a", model: "m1",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d2", filePath: "/f1", timestamp: 0
        )
    ]
    cache.insertMessages(msgs1)
    cache.rebuildAggregates(agent: .claudeCode)

    let result1 = cache.dailyUsageWithBreakdown()
    #expect(result1["2026-06-05"]?.inputTokens == 150)
    #expect(result1["2026-06-05"]?.sessionCount == 2)

    let msgs2 = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 16, sessionId: "s3", projectPath: "/b", model: "m2",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d3", filePath: "/f2", timestamp: 0
        )
    ]
    cache.insertMessages(msgs2)
    cache.rebuildAggregates(agent: .claudeCode)

    let result2 = cache.dailyUsageWithBreakdown()
    #expect(result2["2026-06-05"]?.inputTokens == 200)
    #expect(result2["2026-06-05"]?.models.contains("m1") == true)
    #expect(result2["2026-06-05"]?.models.contains("m2") == true)
    #expect(result2["2026-06-05"]?.sessionCount == 3)
}

@Test func testCacheStoreScanChangesCombined() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let a = (path: "/msg/a.jsonl", mtime: 1000)
    let b = (path: "/msg/b.jsonl", mtime: 2000)
    let m = (path: "/meta/m.json", mtime: 3000)

    let r1 = cache.scanChanges(messageFiles: [a, b], metadataFiles: [m], agent: .claudeCode)
    #expect(r1.changedMessageFiles.map(\.path) == ["/msg/a.jsonl", "/msg/b.jsonl"])
    #expect(r1.changedMetadataFiles.map(\.path) == ["/meta/m.json"])
    #expect(r1.deletedFiles.isEmpty)

    try cache.applyIncrementalUpdate(
        changedFiles: [a, b, m],
        deletedFiles: [],
        newMessages: [],
        agent: .claudeCode,
        fullReplace: true
    )

    let r2 = cache.scanChanges(messageFiles: [a, b], metadataFiles: [m], agent: .claudeCode)
    #expect(r2.changedMessageFiles.isEmpty)
    #expect(r2.changedMetadataFiles.isEmpty)
    #expect(r2.deletedFiles.isEmpty)

    // Drop m from metadata input: it still resolves to deleted because
    // currentPaths is the union of both lists.
    let modifiedB = (path: "/msg/b.jsonl", mtime: 2001)
    let r3 = cache.scanChanges(messageFiles: [a, modifiedB], metadataFiles: [], agent: .claudeCode)
    #expect(r3.changedMessageFiles.map(\.path) == ["/msg/b.jsonl"])
    #expect(r3.changedMetadataFiles.isEmpty)
    #expect(r3.deletedFiles == ["/meta/m.json"])

    // Processing the deletion should drop /meta/m.json from the scan log so
    // it isn't re-reported on the next pass.
    try cache.applyIncrementalUpdate(
        changedFiles: [a, modifiedB],
        deletedFiles: ["/meta/m.json"],
        newMessages: [],
        agent: .claudeCode,
        fullReplace: true
    )

    let r4 = cache.scanChanges(messageFiles: [a, modifiedB], metadataFiles: [], agent: .claudeCode)
    #expect(r4.changedMessageFiles.isEmpty)
    #expect(r4.deletedFiles.isEmpty)
}

@Test func testCacheStoreModelUsage() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let claudeMsgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "claude-sonnet-4-20250514",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mu-d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 11, sessionId: "s2", projectPath: "/a", model: "claude-sonnet-4-20250514",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mu-d2", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s3", projectPath: "/a", model: "claude-opus-4-20250514",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mu-d3", filePath: "/f2", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: claudeMsgs, agent: .claudeCode, fullReplace: true)

    let codexMsg = AssistantMessage(
        agent: .codex, date: "2026-06-05", hour: 15, sessionId: "s4", projectPath: "/a", model: "gpt-4.1",
        inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "mu-d4", filePath: "/f3", timestamp: 0
    )
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [codexMsg], agent: .codex, fullReplace: true)

    // All agents (grouped by normalized_model)
    let all = cache.modelUsage(agent: nil, dateRange: nil)
    #expect(all.count == 3)
    #expect(all[0].model == "gpt-4.1")
    #expect(all[0].totalTokens == 330)
    #expect(all[0].requestCount == 1)
    #expect(all[1].model == "claude-opus-4")
    #expect(all[1].totalTokens == 220)
    #expect(all[1].requestCount == 1)
    #expect(all[2].model == "claude-sonnet-4")
    #expect(all[2].totalTokens == 165)
    #expect(all[2].requestCount == 2)

    // Single agent
    let claude = cache.modelUsage(agent: .claudeCode, dateRange: nil)
    #expect(claude.count == 2)
    #expect(claude[0].model == "claude-opus-4")
    #expect(claude[0].totalTokens == 220)
    #expect(claude[0].requestCount == 1)
    #expect(claude[1].model == "claude-sonnet-4")
    #expect(claude[1].totalTokens == 165)
    #expect(claude[1].requestCount == 2)
}

@Test func testModelUsageByAgentForDate() async throws {
    let cache = CacheStore(dbPath: ":memory:")
    let messages = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 9, sessionId: "s1", projectPath: "/a", model: "claude-sonnet-4",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "am-d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s2", projectPath: "/a", model: "claude-sonnet-4",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "am-d2", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 11, sessionId: "s3", projectPath: "/a", model: "claude-opus-4",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "am-d3", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 12, sessionId: "s4", projectPath: "/a", model: "claude-sonnet-4",
            inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "am-d4", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-06", hour: 9, sessionId: "s5", projectPath: "/a", model: "claude-opus-4",
            inputTokens: 20, outputTokens: 2, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "am-d5", filePath: "/f3", timestamp: 0
        )
    ]
    cache.insertMessages(messages)

    // Query and expected-value snapshot must observe the same engine table;
    // gate + pin so a parallel suite's reload can't swap it between the two.
    try await withPricing(cacheStoreFixturePricing) {
        let all = cache.modelUsageByAgent(date: "2026-06-05", agent: nil)
        #expect(all.count == 2)
        let claude = try #require(all[.claudeCode])
        #expect(claude.count == 2)
        #expect(claude[0].model == "claude-opus-4")
        #expect(claude[0].totalTokens == 220)
        #expect(claude[0].requestCount == 1)
        #expect(claude[1].model == "claude-sonnet-4")
        #expect(claude[1].totalTokens == 165)
        #expect(claude[1].requestCount == 2)

        let prices = PricingEngine.shared.snapshot()
        let expectedOpusCost = prices["claude-opus-4"]?.cost(input: 200, output: 20, cacheCreation: 0, cacheRead: 0) ?? 0
        let expectedSonnetCost = prices["claude-sonnet-4"]?.cost(input: 150, output: 15, cacheCreation: 0, cacheRead: 0) ?? 0
        #expect(claude[0].costUSD == expectedOpusCost)
        #expect(claude[1].costUSD == expectedSonnetCost)

        // The same normalized model stays separate under each agent.
        let codex = try #require(all[.codex])
        #expect(codex.count == 1)
        #expect(codex[0].model == "claude-sonnet-4")
        #expect(codex[0].totalTokens == 330)
        #expect(codex[0].requestCount == 1)
    }

    let codexOnly = cache.modelUsageByAgent(date: "2026-06-05", agent: .codex)
    #expect(codexOnly.count == 1)
    #expect(codexOnly[.codex]?.first?.totalTokens == 330)
    #expect(codexOnly[.claudeCode] == nil)

    let nextDay = cache.modelUsageByAgent(date: "2026-06-06", agent: nil)
    #expect(nextDay.count == 1)
    #expect(nextDay[.claudeCode]?.first?.model == "claude-opus-4")
    #expect(nextDay[.claudeCode]?.first?.totalTokens == 22)
    #expect(nextDay[.claudeCode]?.first?.requestCount == 1)
}

@Test func testModelDailyUsageQuery() async throws {
    let cache = CacheStore(dbPath: ":memory:")

    let msgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-01", hour: 10, sessionId: "s1", projectPath: "/p1", model: "claude-sonnet-4",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdu-d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-03", hour: 11, sessionId: "s2", projectPath: "/p1", model: "claude-opus-4",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdu-d2", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-03", hour: 12, sessionId: "s3", projectPath: "/p1", model: "claude-sonnet-4",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdu-d3", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 9, sessionId: "s4", projectPath: "/p2", model: "gpt-4.1",
            inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdu-d4", filePath: "/f3", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: Array(msgs.prefix(3)), agent: .claudeCode, fullReplace: true)
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [msgs[3]], agent: .codex, fullReplace: true)

    // Full range — sparse by date, models within a date ranked by tokens desc
    let all = cache.modelDailyUsage(agent: nil, dateRange: nil)
    #expect(all.keys.sorted() == ["2026-06-01", "2026-06-03", "2026-06-05"])

    let jun1 = all["2026-06-01"] ?? []
    #expect(jun1.count == 1)
    #expect(jun1[0].model == "claude-sonnet-4")
    #expect(jun1[0].totalTokens == 110)
    #expect(jun1[0].requestCount == 1)

    let jun3 = all["2026-06-03"] ?? []
    #expect(jun3.count == 2)
    let jun3Opus = jun3.first { $0.model == "claude-opus-4" }
    #expect(jun3Opus?.totalTokens == 220)
    let jun3Sonnet = jun3.first { $0.model == "claude-sonnet-4" }
    #expect(jun3Sonnet?.totalTokens == 55)

    // Date-range predicate is inclusive on both ends
    let narrow = cache.modelDailyUsage(agent: nil, dateRange: (start: "2026-06-03", end: "2026-06-03"))
    #expect(narrow.keys.sorted() == ["2026-06-03"])
    #expect(narrow["2026-06-03"]?.count == 2)

    // Agent filter
    let codex = cache.modelDailyUsage(agent: .codex, dateRange: nil)
    #expect(codex.keys.sorted() == ["2026-06-05"])
    #expect(codex["2026-06-05"]?[0].model == "gpt-4.1")

    // Combined agent + range
    let combined = cache.modelDailyUsage(agent: .claudeCode, dateRange: (start: "2026-06-01", end: "2026-06-02"))
    #expect(combined.keys.sorted() == ["2026-06-01"])

    // Cost follows the engine table like every other model query
    await withPricing(cacheStoreFixturePricing) {
        let priced = cache.modelDailyUsage(agent: nil, dateRange: (start: "2026-06-03", end: "2026-06-03"))
        let prices = PricingEngine.shared.snapshot()
        let expectedOpusCost = prices["claude-opus-4"]?.cost(input: 200, output: 20, cacheCreation: 0, cacheRead: 0) ?? 0
        #expect(priced["2026-06-03"]?[0].costUSD == expectedOpusCost)
    }
}

@Test func testProjectUsageQuery() async throws {
    try await withPricing(cacheStoreFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")

        let claudeMsgs = [
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/repos/project-a", model: "claude-sonnet-4-20250514",
                inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pu-d1", filePath: "/f1", timestamp: 0
            ),
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s2", projectPath: "/repos/project-a", model: "claude-sonnet-4-20250514",
                inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pu-d2", filePath: "/f1", timestamp: 0
            ),
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-05", hour: 16, sessionId: "s3", projectPath: "/repos/project-b", model: "claude-opus-4-20250514",
                inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pu-d3", filePath: "/f2", timestamp: 0
            )
        ]
        try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: claudeMsgs, agent: .claudeCode, fullReplace: true)

        let codexMsg = AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 11, sessionId: "s4", projectPath: "/repos/project-a", model: "gpt-4.1",
            inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "pu-d4", filePath: "/f3", timestamp: 0
        )
        try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [codexMsg], agent: .codex, fullReplace: true)

        // All agents — project-a merges across Claude and Codex (regression for off-by-one column index crash)
        let all = cache.projectUsage(agent: nil, dateRange: nil)
        #expect(all.count == 2)
        #expect(all[0].projectPath == "/repos/project-a")
        #expect(all[0].inputTokens == 450)
        #expect(all[0].outputTokens == 45)
        #expect(all[0].totalTokens == 495)
        #expect(all[0].sessionCount == 3)
        #expect(all[0].costUSD > 0)
        #expect(all[1].projectPath == "/repos/project-b")
        #expect(all[1].totalTokens == 220)
        #expect(all[1].sessionCount == 1)
        #expect(all[1].costUSD > 0)

        // Single agent — Claude only
        let claude = cache.projectUsage(agent: .claudeCode, dateRange: nil)
        #expect(claude.count == 2)
        #expect(claude[0].projectPath == "/repos/project-b")
        #expect(claude[0].totalTokens == 220)
        #expect(claude[0].sessionCount == 1)
        #expect(claude[1].projectPath == "/repos/project-a")
        #expect(claude[1].inputTokens == 150)
        #expect(claude[1].outputTokens == 15)
        #expect(claude[1].totalTokens == 165)
        #expect(claude[1].sessionCount == 2)
        #expect(claude[1].costUSD > 0)
    }
}

@Test func testProjectUsageDateRange() async throws {
    try await withPricing(cacheStoreFixturePricing) {
        let cache = CacheStore(dbPath: ":memory:")

        // Three dates, two projects, two models
        let msgs = [
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-01", hour: 10, sessionId: "s1", projectPath: "/p1", model: "claude-sonnet-4-20250514",
                inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pdr-d1", filePath: "/f1", timestamp: 0
            ),
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-05", hour: 11, sessionId: "s2", projectPath: "/p1", model: "claude-opus-4-20250514",
                inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pdr-d2", filePath: "/f2", timestamp: 0
            ),
            AssistantMessage(
                agent: .claudeCode, date: "2026-06-10", hour: 12, sessionId: "s3", projectPath: "/p2", model: "claude-sonnet-4-20250514",
                inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
                dedupKey: "pdr-d3", filePath: "/f3", timestamp: 0
            )
        ]
        try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

        // Narrow window covering only 2026-06-05
        let narrow = cache.projectUsage(agent: nil, dateRange: (start: "2026-06-05", end: "2026-06-05"))
        #expect(narrow.count == 1)
        #expect(narrow[0].projectPath == "/p1")
        #expect(narrow[0].inputTokens == 200)
        #expect(narrow[0].totalTokens == 220)
        #expect(narrow[0].sessionCount == 1)
        #expect(narrow[0].costUSD > 0)

        // Wider window 06-01..06-05 — p1 only (sums sonnet from 06-01 and opus from 06-05)
        let wide = cache.projectUsage(agent: nil, dateRange: (start: "2026-06-01", end: "2026-06-05"))
        #expect(wide.count == 1)
        #expect(wide[0].projectPath == "/p1")
        #expect(wide[0].inputTokens == 300)   // 100 + 200
        #expect(wide[0].totalTokens == 330)   // 110 + 220
        #expect(wide[0].sessionCount == 2)

        // Full range via nil — regression guard for the aggregate removal
        let allTime = cache.projectUsage(agent: nil, dateRange: nil)
        #expect(allTime.count == 2)
        let p1All = allTime.first { $0.projectPath == "/p1" }!
        #expect(p1All.totalTokens == 330) // 110 + 220
        let p2All = allTime.first { $0.projectPath == "/p2" }!
        #expect(p2All.totalTokens == 330)
    }
}

@Test func testModelUsageDateRange() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let msgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-01", hour: 10, sessionId: "s1", projectPath: "/p1", model: "claude-sonnet-4-20250514",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdr-d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 11, sessionId: "s2", projectPath: "/p1", model: "claude-opus-4-20250514",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdr-d2", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-10", hour: 12, sessionId: "s3", projectPath: "/p2", model: "claude-sonnet-4-20250514",
            inputTokens: 300, outputTokens: 30, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "mdr-d3", filePath: "/f3", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    // Window covering only 2026-06-05 — should only see opus tokens
    let narrow = cache.modelUsage(agent: nil, dateRange: (start: "2026-06-05", end: "2026-06-05"))
    #expect(narrow.count == 1)
    #expect(narrow[0].model == "claude-opus-4")
    #expect(narrow[0].totalTokens == 220)

    // Window 06-01..06-05 — sonnet from 06-01 + opus from 06-05
    let wide = cache.modelUsage(agent: nil, dateRange: (start: "2026-06-01", end: "2026-06-05"))
    #expect(wide.count == 2)
    #expect(wide[0].model == "claude-opus-4")
    #expect(wide[0].totalTokens == 220)
    #expect(wide[1].model == "claude-sonnet-4")
    #expect(wide[1].totalTokens == 110)

    // Full range via nil — regression guard
    let allTime = cache.modelUsage(agent: nil, dateRange: nil)
    #expect(allTime.count == 2)
    let sonnet = allTime.first { $0.model == "claude-sonnet-4" }!
    #expect(sonnet.totalTokens == 440)  // 110 + 330
    let opus = allTime.first { $0.model == "claude-opus-4" }!
    #expect(opus.totalTokens == 220)
}

@Test func testModelFriendlyName() throws {
    // Claude
    #expect(ModelUsage.friendlyName("claude-sonnet-4-20250514") == "Sonnet-4")
    #expect(ModelUsage.friendlyName("claude-opus-4-20250514") == "Opus-4")
    #expect(ModelUsage.friendlyName("claude-3-5-sonnet-20241022") == "Sonnet-3.5")
    #expect(ModelUsage.friendlyName("claude-3-opus-20240229") == "Opus-3")
    #expect(ModelUsage.friendlyName("claude-3-haiku-20240307") == "Haiku-3")

    // GPT
    #expect(ModelUsage.friendlyName("gpt-4.1") == "GPT-4.1")
    #expect(ModelUsage.friendlyName("gpt-4o-mini") == "GPT-4o-Mini")

    // OpenAI o-series
    #expect(ModelUsage.friendlyName("o3") == "o3")
    #expect(ModelUsage.friendlyName("o3-mini") == "o3-Mini")
    #expect(ModelUsage.friendlyName("o4-mini") == "o4-Mini")

    // Edge cases
    #expect(ModelUsage.friendlyName("unknown") == "Unknown")
    #expect(ModelUsage.friendlyName("") == "Unknown")
    #expect(ModelUsage.friendlyName("some-new-model") == "Some-New-Model")

    // DeepSeek
    #expect(ModelUsage.friendlyName("deepseek-chat") == "DeepSeek-Chat")
    #expect(ModelUsage.friendlyName("deepseek-reasoner") == "DeepSeek-Reasoner")
    #expect(ModelUsage.friendlyName("deepseek-v3") == "DeepSeek-V3")

    // GLM
    #expect(ModelUsage.friendlyName("glm-4") == "GLM-4")
    #expect(ModelUsage.friendlyName("glm-4-flash") == "GLM-4-Flash")

    // Qwen
    #expect(ModelUsage.friendlyName("qwen-72b-chat") == "Qwen-72b-Chat")

    // Gemini
    #expect(ModelUsage.friendlyName("gemini-3-pro-preview") == "Gemini-3-Pro-Preview")
    #expect(ModelUsage.friendlyName("gemini-3.5-flash") == "Gemini-3.5-Flash")

    // Grok
    #expect(ModelUsage.friendlyName("grok-4.3") == "Grok-4.3")

    // Kimi
    #expect(ModelUsage.friendlyName("kimi-k2.6") == "Kimi-K2.6")
    #expect(ModelUsage.friendlyName("k3") == "Kimi-K3")
    #expect(ModelUsage.friendlyName("k3.1-pro") == "Kimi-K3.1-Pro")

    // MiniMax (case-insensitive)
    #expect(ModelUsage.friendlyName("minimax-m2.7") == "MiniMax-M2.7")
    #expect(ModelUsage.friendlyName("MiniMax-M2.7") == "MiniMax-M2.7")

    // StepFun
    #expect(ModelUsage.friendlyName("step-3.5-flash") == "Step-3.5-Flash")

    // MiMo
    #expect(ModelUsage.friendlyName("mimo-v2.5-pro") == "MiMo-V2.5-Pro")

    // Doubao
    #expect(ModelUsage.friendlyName("doubao-seed-2-0-code-preview") == "Doubao-Seed-2.0-Code-Preview")

    // Ark Code
    #expect(ModelUsage.friendlyName("ark-code-latest") == "Ark-Code-Latest")

    // Qianfan
    #expect(ModelUsage.friendlyName("qianfan-code-latest") == "Qianfan-Code-Latest")

    // Ling (BaiLing)
    #expect(ModelUsage.friendlyName("ling-2.5-1t") == "Ling-2.5-1t")

    // LongCat (case-insensitive)
    #expect(ModelUsage.friendlyName("longcat-flash-chat") == "LongCat-Flash-Chat")

    // KAT-Coder (case-insensitive)
    #expect(ModelUsage.friendlyName("kat-coder-pro-v1") == "KAT-Coder-Pro-V1")

    // Provider-prefixed variants
    #expect(ModelUsage.friendlyName("deepseek/deepseek-v3.2") == "DeepSeek-V3.2")
    #expect(ModelUsage.friendlyName("google/gemini-3-pro-preview") == "Gemini-3-Pro-Preview")
    #expect(ModelUsage.friendlyName("anthropic/claude-sonnet-4-20250514") == "Sonnet-4")
    #expect(ModelUsage.friendlyName("moonshot/kimi-k2.6") == "Kimi-K2.6")
    #expect(ModelUsage.friendlyName("google/gemini-3.5-flash") == "Gemini-3.5-Flash")
    #expect(ModelUsage.friendlyName("Pro/MiniMaxAI/MiniMax-M2.7") == "MiniMax-M2.7")
}

@Test func testHourlyUsageQuery() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let msgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 9, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "h1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 9, sessionId: "s2", projectPath: "/a", model: "m1",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "h2", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s3", projectPath: "/a", model: "m1",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "h3", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 14, sessionId: "s4", projectPath: "/a", model: "m2",
            inputTokens: 80, outputTokens: 8, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "h4", filePath: "/f3", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [msgs[3]], agent: .codex, fullReplace: true)

    // All agents
    let all = cache.hourlyUsage(date: "2026-06-05", agent: nil)
    #expect(all.count == 2)
    #expect(all[0].hour == 9)
    #expect(all[0].inputTokens == 150)
    #expect(all[0].outputTokens == 15)
    #expect(all[1].hour == 14)
    #expect(all[1].inputTokens == 280)
    #expect(all[1].outputTokens == 28)

    // Single agent
    let claude = cache.hourlyUsage(date: "2026-06-05", agent: .claudeCode)
    #expect(claude.count == 2)
    #expect(claude[0].hour == 9)
    #expect(claude[0].inputTokens == 150)
    #expect(claude[1].hour == 14)
    #expect(claude[1].inputTokens == 200)

    // Non-existent date
    let empty = cache.hourlyUsage(date: "2026-01-01", agent: nil)
    #expect(empty.isEmpty)
}

@Test func testCacheStoreInsertAndAggregate() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let messages = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 14, sessionId: "s2", projectPath: "/b", model: "m2",
            inputTokens: 200, outputTokens: 20, cacheCreationTokens: 5, cacheReadTokens: 0,
            dedupKey: "d2", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-06", hour: 9, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 10,
            dedupKey: "d3", filePath: "/f1", timestamp: 0
        )
    ]
    cache.insertMessages(messages)
    cache.rebuildAggregates(agent: .claudeCode)

    let result = cache.dailyUsage(agent: .claudeCode)
    #expect(result["2026-06-05"]?.inputTokens == 300)
    #expect(result["2026-06-05"]?.outputTokens == 30)
    #expect(result["2026-06-05"]?.cacheCreationTokens == 5)
    #expect(result["2026-06-05"]?.sessionCount == 2)
    #expect(result["2026-06-05"]?.models == ["m1", "m2"])

    #expect(result["2026-06-06"]?.inputTokens == 50)
    #expect(result["2026-06-06"]?.sessionCount == 1)
}

@Test func testUnionActiveHoursAcrossAgents() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let claudeMsgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 9, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "u1", filePath: "/f1", timestamp: 0
        ),
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s2", projectPath: "/a", model: "m1",
            inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "u2", filePath: "/f1", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: claudeMsgs, agent: .claudeCode, fullReplace: true)

    let codexMsgs = [
        AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 10, sessionId: "s3", projectPath: "/a", model: "m2",
            inputTokens: 80, outputTokens: 8, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "u3", filePath: "/f2", timestamp: 0
        ),
        AssistantMessage(
            agent: .codex, date: "2026-06-05", hour: 14, sessionId: "s4", projectPath: "/a", model: "m2",
            inputTokens: 60, outputTokens: 6, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "u4", filePath: "/f2", timestamp: 0
        )
    ]
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: codexMsgs, agent: .codex, fullReplace: true)

    let result = cache.dailyUsageWithBreakdown()
    // Union across agents counts DISTINCT hours regardless of agent: {9, 10, 14} = 3.
    // Do NOT replace with MAX(per-agent) — that would yield 2.
    #expect(result["2026-06-05"]?.activeHours == 3)
    #expect(result["2026-06-05"]?.perAgentBreakdown[.claudeCode]?.activeHours == 2)
    #expect(result["2026-06-05"]?.perAgentBreakdown[.codex]?.activeHours == 2)
}

// Pinned to detect accidental schemaSQL whitespace changes that would wipe
// user caches. When schemaSQL changes, recompute the FNV-1a hash and update:
//   $ swift -e 'let s = "..."; var h: UInt32 = 2166136261; for b in s.utf8 { h ^= UInt32(b); h &*= 16777619 }; print(Int32(bitPattern: h))'
// (paste the new schemaSQL as `s`). See CacheStore.schemaVersion for the
// actual algorithm.
@Test func testSchemaVersionIsPinned() throws {
    #expect(CacheStore.schemaVersion == -1844476020)
}

// Simulates an upgrade from a previous schema version: seed a real file DB,
// overwrite PRAGMA user_version to a stale value, reopen CacheStore, and
// verify init wiped and rebuilt at the current schemaVersion.
@Test func testWipesFileDBWhenSchemaVersionChanges() throws {
    let tmpDir = NSTemporaryDirectory()
    let dbPath = (tmpDir as NSString).appendingPathComponent("tu-wipe-test-\(UUID().uuidString).db")
    defer { try? FileManager.default.removeItem(atPath: dbPath) }

    let seed = CacheStore(dbPath: dbPath)
    #expect(FileManager.default.fileExists(atPath: dbPath))
    #expect(readUserVersion(dbPath) == CacheStore.schemaVersion)

    let msgs = [
        AssistantMessage(
            agent: .claudeCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
            inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
            dedupKey: "d1", filePath: "/f1", timestamp: 0
        )
    ]
    try seed.applyIncrementalUpdate(changedFiles: [(path: "/f1", mtime: 1000)], deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)
    #expect(seed.dailyUsage(agent: .claudeCode)["2026-06-05"]?.inputTokens == 100)

    overwriteUserVersion(dbPath, 1)
    #expect(readUserVersion(dbPath) == 1)

    let after = CacheStore(dbPath: dbPath)

    #expect(readUserVersion(dbPath) == CacheStore.schemaVersion)
    #expect(after.dailyUsage(agent: .claudeCode)["2026-06-05"] == nil)
}

@Test func testCacheStoreLastScanTimeAgentIsolation() throws {
    let cache = CacheStore(dbPath: ":memory:")

    // Empty cache → nil for every agent
    #expect(cache.lastScanTime(agent: .openCode) == nil)
    #expect(cache.lastScanTime(agent: .codex) == nil)

    // Seed a scan for .openCode via applyIncrementalUpdate (which calls markFilesScanned)
    let msg = AssistantMessage(
        agent: .openCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
        inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "ls1", filePath: "/db/opencode.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/db/opencode.db", mtime: 1000)], deletedFiles: [],
        newMessages: [msg], agent: .openCode, fullReplace: true
    )

    // .openCode now has a scan time; .codex stays nil
    #expect(cache.lastScanTime(agent: .openCode) != nil)
    #expect(cache.lastScanTime(agent: .codex) == nil)
}

@Test func testCacheStoreIncrementalUpsertPreservesOtherKeys() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let initial = AssistantMessage(
        agent: .openCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
        inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "A", filePath: "/db/opencode.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/db/opencode.db", mtime: 1000)], deletedFiles: [],
        newMessages: [initial], agent: .openCode, fullReplace: true
    )

    // Incremental upsert with a different dedupKey — full-replace path would wipe the agent's rows,
    // but fullReplace=false must leave A in place and only insert B.
    let incremental = AssistantMessage(
        agent: .openCode, date: "2026-06-06", hour: 11, sessionId: "s2", projectPath: "/b", model: "m2",
        inputTokens: 200, outputTokens: 20, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "B", filePath: "/db/opencode.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [incremental], agent: .openCode, fullReplace: false)

    let breakdown = cache.dailyUsageWithBreakdown()
    #expect(breakdown["2026-06-05"]?.inputTokens == 100)
    #expect(breakdown["2026-06-06"]?.inputTokens == 200)
}

@Test func testCacheStoreIncrementalUpsertReplacesSameKey() throws {
    let cache = CacheStore(dbPath: ":memory:")

    let initial = AssistantMessage(
        agent: .openCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
        inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "A", filePath: "/db/opencode.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(
        changedFiles: [(path: "/db/opencode.db", mtime: 1000)], deletedFiles: [],
        newMessages: [initial], agent: .openCode, fullReplace: true
    )

    // Incremental upsert with the SAME dedupKey but different token counts — INSERT OR REPLACE
    // on (dedup_key, agent) PK should overwrite, not duplicate.
    let updated = AssistantMessage(
        agent: .openCode, date: "2026-06-05", hour: 10, sessionId: "s1", projectPath: "/a", model: "m1",
        inputTokens: 500, outputTokens: 50, cacheCreationTokens: 0, cacheReadTokens: 0,
        dedupKey: "A", filePath: "/db/opencode.db", timestamp: 0
    )
    try cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: [], newMessages: [updated], agent: .openCode, fullReplace: false)

    let breakdown = cache.dailyUsageWithBreakdown()
    #expect(breakdown["2026-06-05"]?.inputTokens == 500)
    #expect(breakdown["2026-06-05"]?.outputTokens == 50)
    #expect(breakdown["2026-06-05"]?.sessionCount == 1)
}

@Test func testApplyIncrementalUpdateThrowsWhenDatabaseNotOpen() throws {
    // Path inside a non-existent directory: sqlite3_open_v2 fails, leaving CacheStore.db nil.
    let store = CacheStore(dbPath: "/nonexistent-dir-\(UUID().uuidString)/cache.db")
    #expect(throws: CacheStoreError.self) {
        try store.applyIncrementalUpdate(
            changedFiles: [],
            deletedFiles: [],
            newMessages: [],
            agent: .claudeCode,
            fullReplace: true
        )
    }
}

private func overwriteUserVersion(_ path: String, _ version: Int32) {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, let db else { return }
    defer { sqlite3_close(db) }
    sqlite3_exec(db, "PRAGMA user_version = \(version)", nil, nil, nil)
}

private func readUserVersion(_ path: String) -> Int32 {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, let db else { return 0 }
    defer { sqlite3_close(db) }
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &stmt, nil) == SQLITE_OK else { return 0 }
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
    return sqlite3_column_int(stmt, 0)
}
