import Foundation
import Testing
@testable import tu

@Test func testCodexReviewModelResolverUsesExplicitParent() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let parentId = "11111111-1111-1111-1111-111111111111"
    let reviewId = "22222222-2222-2222-2222-222222222222"
    let unrelatedId = "33333333-3333-3333-3333-333333333333"
    let parent = try writeFile(
        dir,
        name: "rollout-2026-06-05T09-58-00-\(parentId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-05T01:58:00.000Z","payload":{"id":"\(parentId)","cwd":"/project","thread_source":"user"}}
        {"type":"turn_context","timestamp":"2026-06-05T01:58:01.000Z","payload":{"model":"gpt-5.5","cwd":"/project"}}
        """
    )
    let review = try writeFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-05T02:00:00.000Z","payload":{"id":"\(reviewId)","parent_thread_id":"\(parentId)","cwd":"/project","thread_source":"subagent","source":{"subagent":{"other":"guardian"}}}}
        {"type":"turn_context","timestamp":"2026-06-05T02:00:01.000Z","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )
    let unrelated = try writeFile(
        dir,
        name: "rollout-2026-06-04T10-00-00-\(unrelatedId).jsonl",
        content: """
        {"type":"session_meta","timestamp":"2026-06-04T02:00:00.000Z","payload":{"id":"\(unrelatedId)","cwd":"/project","thread_source":"user"}}
        {"type":"turn_context","timestamp":"2026-06-04T02:00:01.000Z","payload":{"model":"gpt-5.4","cwd":"/project"}}
        """
    )

    let resolver = CodexReviewModelResolver()
    resolver.setAvailableFiles([review.path, parent.path, unrelated.path])

    #expect(resolver.model(forReviewFile: review.path) == "gpt-5.5")
}

@Test func testCodexReviewModelResolverReturnsNilWhenParentMissing() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let reviewId = "22222222-2222-2222-2222-222222222222"
    let review = try writeFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","payload":{"id":"\(reviewId)","parent_thread_id":"non-existent-parent","cwd":"/project"}}
        {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )

    let resolver = CodexReviewModelResolver()
    resolver.setAvailableFiles([])

    #expect(resolver.model(forReviewFile: review.path) == nil)
}

@Test func testCodexReviewModelResolverReturnsNilWhenNoParentThreadId() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let reviewId = "22222222-2222-2222-2222-222222222222"
    let review = try writeFile(
        dir,
        name: "rollout-2026-06-05T10-00-00-\(reviewId).jsonl",
        content: """
        {"type":"session_meta","payload":{"id":"\(reviewId)","cwd":"/project"}}
        {"type":"turn_context","payload":{"model":"codex-auto-review","cwd":"/project"}}
        """
    )

    // No setAvailableFiles call: no parent_thread_id means resolution short-
    // circuits before the file index is consulted.
    let resolver = CodexReviewModelResolver()

    #expect(resolver.model(forReviewFile: review.path) == nil)
}
