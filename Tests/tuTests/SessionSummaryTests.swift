import Foundation
import Testing
@testable import tu

private func makeSession(
    agent: Agent = .claudeCode,
    projectPath: String = "/a/b",
    sessionId: String = "s1",
    startedAt: TimeInterval = 0,
    endedAt: TimeInterval = 0,
    inputTokens: Int = 0,
    outputTokens: Int = 0,
    cacheCreationTokens: Int = 0,
    cacheReadTokens: Int = 0,
    costUSD: Double = 0,
    models: [String] = []
) -> SessionSummary {
    SessionSummary(
        sessionId: sessionId,
        agent: agent,
        projectPath: projectPath,
        title: nil,
        startedAt: startedAt,
        endedAt: endedAt,
        date: "2026-06-25",
        requestCount: 0,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheCreationTokens: cacheCreationTokens,
        cacheReadTokens: cacheReadTokens,
        costUSD: costUSD,
        models: models
    )
}

@Test func testSessionSummaryTotalTokensSumsTiers() {
    let session = makeSession(
        inputTokens: 100, outputTokens: 50,
        cacheCreationTokens: 30, cacheReadTokens: 20
    )
    #expect(session.totalTokens == 200)
}

@Test func testSessionSummaryDurationFromTimestamps() {
    let session = makeSession(agent: .codex, startedAt: 1000, endedAt: 1600)
    #expect(session.durationSeconds == 600)
}

@Test func testSessionSummaryIsMultiModel() {
    #expect(!makeSession(models: ["Opus-3"]).isMultiModel)
    #expect(makeSession(models: ["Opus-3", "Sonnet-4"]).isMultiModel)
}

@Test func testSessionSummaryIdIsCompositeKey() {
    let session = makeSession(agent: .claudeCode, projectPath: "/p", sessionId: "abc")
    #expect(session.id == "claude_code|/p|abc")
}

@Test func testSessionSummaryZeroCostIsValid() {
    let session = makeSession(
        agent: .codex, projectPath: "/",
        inputTokens: 5, outputTokens: 5,
        cacheCreationTokens: 5, cacheReadTokens: 5,
        costUSD: 0
    )
    #expect(session.totalTokens == 20)
    #expect(session.costUSD == 0)
}
