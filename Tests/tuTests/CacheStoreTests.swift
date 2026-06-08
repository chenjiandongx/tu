import Testing
@testable import tu

@Test func testCacheStoreMergeAndGet() {
    let cache = CacheStore()
    cache.fullRebuild()

    let msgs1 = [
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", sessionId: "s1", projectPath: "/a", model: "m1", inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: "d1", filePath: "/f1"),
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", sessionId: "s2", projectPath: "/a", model: "m1", inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: "d2", filePath: "/f1")
    ]
    cache.insertMessages(msgs1)
    cache.rebuildAggregates(agent: .claudeCode)

    let result1 = cache.getDailyUsage()
    #expect(result1["2026-06-05"]?.inputTokens == 150)
    #expect(result1["2026-06-05"]?.sessionCount == 2)

    let msgs2 = [
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", sessionId: "s3", projectPath: "/b", model: "m2", inputTokens: 50, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: "d3", filePath: "/f2")
    ]
    cache.insertMessages(msgs2)
    cache.rebuildAggregates(agent: .claudeCode)

    let result2 = cache.getDailyUsage()
    #expect(result2["2026-06-05"]?.inputTokens == 200)
    #expect(result2["2026-06-05"]?.models.contains("m1") == true)
    #expect(result2["2026-06-05"]?.models.contains("m2") == true)
    #expect(result2["2026-06-05"]?.sessionCount == 3)
}

@Test func testCacheStoreIncrementalScan() {
    let cache = CacheStore()
    cache.fullRebuild()

    let files = [
        (path: "/tmp/test1.jsonl", mtime: 1000),
        (path: "/tmp/test2.jsonl", mtime: 2000)
    ]

    // First time: all files are changed (nothing in scan log)
    let changed1 = cache.getChangedFiles(allFiles: files, agent: .claudeCode)
    #expect(changed1.count == 2)

    let msgs = [
        AssistantMessage(agent: .claudeCode, date: "2026-06-05", sessionId: "s1", projectPath: "/a", model: "m1", inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: "d1", filePath: "/tmp/test1.jsonl")
    ]
    cache.applyIncrementalUpdate(changedFiles: files, deletedFiles: [], newMessages: msgs, agent: .claudeCode, fullReplace: true)

    // Second time: nothing changed
    let changed2 = cache.getChangedFiles(allFiles: files, agent: .claudeCode)
    #expect(changed2.isEmpty)

    // Modified file: only the changed file is returned
    let modifiedFiles = [
        (path: "/tmp/test1.jsonl", mtime: 1000),
        (path: "/tmp/test2.jsonl", mtime: 2001)
    ]
    let changed3 = cache.getChangedFiles(allFiles: modifiedFiles, agent: .claudeCode)
    #expect(changed3.count == 1)
    #expect(changed3[0].path == "/tmp/test2.jsonl")

    // Deleted file: only the removed file is returned
    let remainingFiles = [
        (path: "/tmp/test1.jsonl", mtime: 1000)
    ]
    let deleted = cache.getDeletedFiles(allFiles: remainingFiles, agent: .claudeCode)
    #expect(deleted == ["/tmp/test2.jsonl"])

    // Process deletion — scan log entry should be cleaned up
    cache.applyIncrementalUpdate(changedFiles: [], deletedFiles: deleted, newMessages: [], agent: .claudeCode, fullReplace: true)

    // After cleanup, deleted files should not be reported again
    let deletedAgain = cache.getDeletedFiles(allFiles: remainingFiles, agent: .claudeCode)
    #expect(deletedAgain.isEmpty)
}
