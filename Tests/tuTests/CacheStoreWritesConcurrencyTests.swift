import Foundation
import Testing
@testable import tu

// Regression guard for the queue.sync wrap on lastScanTime (Plan 1 Phase 5).
// Pre-fix, lastScanTime bypassed the serial queue and read the db pointer
// directly. Under Swift 6 strict concurrency with concurrent writers, this
// would race against applyIncrementalUpdate's queue.sync'd write block.
//
// The test cannot assert "no EXC_BAD_ACCESS" directly (the test runner
// catches crashes). Survival to completion is the assertion: if the queue
// deadlocks or SQLite returns SQLITE_MISUSE under contention, the test
// hangs or fails. The final-state check verifies reads still return
// consistent values after concurrent writes.
@Test func testCacheStoreConcurrentReadsAndWritesSurvive() async {
    let cache = CacheStore(dbPath: ":memory:")
    let agent = Agent.claudeCode

    // 200 mixed tasks: even-indexed writers, odd-indexed readers.
    await withTaskGroup(of: Void.self) { group in
        for i in 0..<200 {
            if i.isMultiple(of: 2) {
                group.addTask {
                    let msgs = [AssistantMessage(
                        agent: agent, date: "2026-06-01", hour: 9, sessionId: "s\(i)",
                        projectPath: "/p", model: "m",
                        inputTokens: 10, outputTokens: 0,
                        cacheCreationTokens: 0, cacheReadTokens: 0,
                        dedupKey: "d\(i)", filePath: "/f\(i)", timestamp: 0
                    )]
                    cache.applyIncrementalUpdate(
                        changedFiles: [(path: "/f\(i)", mtime: i)],
                        deletedFiles: [],
                        newMessages: msgs,
                        agent: agent,
                        fullReplace: false
                    )
                }
            } else {
                group.addTask {
                    _ = cache.lastScanTime(agent: agent)
                }
            }
        }
    }

    // After all writes complete, lastScanTime must return a positive value:
    // proves the queue.sync'd read still works after the contention.
    let final = cache.lastScanTime(agent: agent)
    #expect(final != nil)
    #expect(final! > 0)
}
