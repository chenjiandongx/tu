import Testing
@testable import tu

@Test func testCacheStoreMergeAndGet() {
    let cache = CacheStore()
    cache.fullRebuild()

    let usage1: [String: DailyUsage] = [
        "2026-06-05": DailyUsage(date: "2026-06-05", inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0, totalTokens: 110, sessionCount: 2, sessions: ["s1", "s2"], models: ["m1"], projects: ["/a"], perAgentBreakdown: [:]),
    ]
    cache.mergeDailyUsage(usage1)

    let result1 = cache.getDailyUsage()
    #expect(result1["2026-06-05"]?.inputTokens == 100)
    #expect(result1["2026-06-05"]?.sessionCount == 2)

    // Merge additional data for same date
    let usage2: [String: DailyUsage] = [
        "2026-06-05": DailyUsage(date: "2026-06-05", inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0, totalTokens: 55, sessionCount: 1, sessions: ["s3"], models: ["m2"], projects: ["/b"], perAgentBreakdown: [:]),
    ]
    cache.mergeDailyUsage(usage2)

    let result2 = cache.getDailyUsage()
    #expect(result2["2026-06-05"]?.inputTokens == 150)
    #expect(result2["2026-06-05"]?.models.contains("m1") == true)
    #expect(result2["2026-06-05"]?.models.contains("m2") == true)
    #expect(result2["2026-06-05"]?.sessionCount == 3)
}

@Test func testCacheStoreIncrementalScan() {
    let cache = CacheStore()
    cache.fullRebuild()

    let files = [
        (path: "/tmp/test1.jsonl", mtime: 1000),
        (path: "/tmp/test2.jsonl", mtime: 2000),
    ]

    // First time: all files need scanning
    let toScan1 = cache.getFilesToScan(allFiles: files)
    #expect(toScan1.count == 2)

    cache.markFilesScanned(files)
    cache.mergeDailyUsage(["2026-06-05": DailyUsage(date: "2026-06-05", inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0, totalTokens: 110, sessionCount: 1, sessions: [], models: [], projects: [], perAgentBreakdown: [:])])

    // Second time: nothing needs scanning (files unchanged + data exists)
    let toScan2 = cache.getFilesToScan(allFiles: files)
    #expect(toScan2.isEmpty)

    // Modified file: triggers full rescan (returns all files)
    let modifiedFiles = [
        (path: "/tmp/test1.jsonl", mtime: 1000),
        (path: "/tmp/test2.jsonl", mtime: 2001), // changed
    ]
    let toScan3 = cache.getFilesToScan(allFiles: modifiedFiles)
    #expect(toScan3.count == 2)
}
