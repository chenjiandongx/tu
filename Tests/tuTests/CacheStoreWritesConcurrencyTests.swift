import Foundation
import Testing
@testable import tu

// Smoke test that lastScanTime's queue.sync wrap does not deadlock when
// readers and writers run concurrently on :memory:. Does NOT catch data
// races (the test runner crashes on EXC_BAD_ACCESS rather than failing
// gracefully); survival to completion + a consistent final read is the
// assertion.
@Test func testCacheStoreConcurrentReadsAndWritesSurvive() async throws {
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
                    try? cache.applyIncrementalUpdate(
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

    let final = cache.lastScanTime(agent: agent)
    #expect(final != nil)
    #expect(final! > 0)
}
