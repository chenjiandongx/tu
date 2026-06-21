import Foundation
import os
import Testing
@testable import tu

private func writeScannerTestFile(_ dir: URL, name: String, content: String) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}

@Test func testCodexReviewModelResolverUsesExplicitParent() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let parentId = "11111111-1111-1111-1111-111111111111"
    let reviewId = "22222222-2222-2222-2222-222222222222"
    let unrelatedId = "33333333-3333-3333-3333-333333333333"
    let parent = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-05T09-58-00-\(parentId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-05T01:58:00.000Z","payload":{"id":"\(parentId)","cwd":"/project","thread_source":"user"}}
        {"type":"turn_context","timestamp":"2026-06-05T01:58:01.000Z","payload":{"model":"gpt-5.5","cwd":"/project"}}
        """
    )
    let review = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-05T02:00:00.000Z","payload":{"id":"\(reviewId)","parent_thread_id":"\(parentId)","cwd":"/project","thread_source":"subagent","source":{"subagent":{"other":"guardian"}}}}
        {"type":"turn_context","timestamp":"2026-06-05T02:00:01.000Z","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )
    let unrelated = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-04T10-00-00-\(unrelatedId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-04T02:00:00.000Z","payload":{"id":"\(unrelatedId)","cwd":"/project","thread_source":"user"}}
        {"type":"turn_context","timestamp":"2026-06-04T02:00:01.000Z","payload":{"model":"gpt-5.4","cwd":"/project"}}
        """
    )
    let allFiles = [
        (path: review.path, mtime: 100),
        (path: parent.path, mtime: 90),
        (path: unrelated.path, mtime: 80)
    ]
    let resolver = CodexReviewModelResolver(allFilesProvider: { allFiles })

    let model = resolver.model(forReviewFile: review.path)

    #expect(model == "gpt-5.5")
}

@Test func testCodexReviewModelResolverReturnsNilWhenParentMissing() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let reviewId = "22222222-2222-2222-2222-222222222222"
    let review = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","payload":{"id":"\(reviewId)","parent_thread_id":"non-existent-parent","cwd":"/project"}}
        {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )

    let calls = OSAllocatedUnfairLock(initialState: 0)
    let resolver = CodexReviewModelResolver {
        calls.withLock { $0 += 1 }
        return []
    }

    let model = resolver.model(forReviewFile: review.path)

    #expect(model == nil)
    // pathBySessionId builds an index from allFiles on demand — exactly once
    // even across multiple lookups, because the index is cached.
    _ = resolver.model(forReviewFile: review.path)
    #expect(calls.withLock { $0 } == 1)
}

@Test func testCodexReviewModelResolverReturnsNilWhenNoParentThreadId() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let reviewId = "22222222-2222-2222-2222-222222222222"
    let review = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","payload":{"id":"\(reviewId)","cwd":"/project"}}
        {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )

    let calls = OSAllocatedUnfairLock(initialState: 0)
    let resolver = CodexReviewModelResolver {
        calls.withLock { $0 += 1 }
        return []
    }

    let model = resolver.model(forReviewFile: review.path)

    // No parent_thread_id → short-circuit before pathBySessionId is touched.
    #expect(model == nil)
    #expect(calls.withLock { $0 } == 0)
}

@Test func testCodexReviewModelResolverMemoizesAnswerPerPath() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let reviewId = "22222222-2222-2222-2222-222222222222"
    let review = try writeScannerTestFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","payload":{"id":"\(reviewId)","parent_thread_id":"missing","cwd":"/project"}}
        {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )

    let calls = OSAllocatedUnfairLock(initialState: 0)
    let resolver = CodexReviewModelResolver {
        calls.withLock { $0 += 1 }
        return []
    }

    let first = resolver.model(forReviewFile: review.path)
    let second = resolver.model(forReviewFile: review.path)
    let third = resolver.model(forReviewFile: review.path)

    #expect(first == nil)
    #expect(second == nil)
    #expect(third == nil)
    // Answer memoized after first lookup; subsequent calls don't re-enumerate.
    #expect(calls.withLock { $0 } == 1)
}
