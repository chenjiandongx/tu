import Foundation
import Testing
@testable import tu

// Pins drill-down state transitions on WallViewModel: openProjectSessions
// populates sessionsForProject, backToProjects clears it, and filter changes
// (agent / time range) keep the user drilled in rather than auto-popping.

// Seeds must land inside the VM's default rolling time range regardless of
// when the suite runs — a hardcoded date silently rotted out of the window.
private func seedMessage(
    agent: Agent = .claudeCode,
    sessionId: String,
    projectPath: String,
    dedupKey: String,
    timestamp: Double
) -> AssistantMessage {
    AssistantMessage(
        agent: agent,
        date: dateFormatter.string(from: .now),
        hour: 9,
        sessionId: sessionId,
        projectPath: projectPath,
        model: "claude-sonnet-4",
        inputTokens: 100,
        outputTokens: 0,
        cacheCreationTokens: 0,
        cacheReadTokens: 0,
        dedupKey: dedupKey,
        filePath: "/f",
        timestamp: timestamp
    )
}

@Test @MainActor func testOpenProjectSetsDrilledPath() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        seedMessage(sessionId: "s1", projectPath: "/alpha", dedupKey: "d1", timestamp: 1000),
        seedMessage(sessionId: "s2", projectPath: "/alpha", dedupKey: "d2", timestamp: 2000)
    ])
    let vm = WallViewModel(providers: [], cache: cache)
    vm.changeTab(.project)

    vm.openProjectSessions("/alpha")

    #expect(vm.projectDrillDown?.path == "/alpha")
    #expect(vm.projectDrillDown?.sessions.count == 2)
    // Both messages land on today → one dense trend bucket of 200 tokens,
    // with bounds snapshotted from the query window.
    #expect(vm.projectDrillDown?.trendDaily[dateFormatter.string(from: .now)] == 200)
    #expect(vm.projectDrillDown?.trendBounds != nil)
}

@Test @MainActor func testBackClearsDrilledPath() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        seedMessage(sessionId: "s1", projectPath: "/alpha", dedupKey: "d1", timestamp: 1000)
    ])
    let vm = WallViewModel(providers: [], cache: cache)
    vm.changeTab(.project)
    vm.openProjectSessions("/alpha")

    vm.backToProjects()

    // The payload is one value: nil covers sessions + trend alike.
    #expect(vm.projectDrillDown?.path == nil)
}

@Test @MainActor func testFilterChangeKeepsDrillDown() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages([
        seedMessage(agent: .claudeCode, sessionId: "s1", projectPath: "/alpha",
                    dedupKey: "d1", timestamp: 1000),
        seedMessage(agent: .codex, sessionId: "s2", projectPath: "/alpha",
                    dedupKey: "d2", timestamp: 2000)
    ])
    let vm = WallViewModel(providers: [], cache: cache)
    vm.changeTab(.project)
    vm.openProjectSessions("/alpha")
    #expect(vm.projectDrillDown?.path == "/alpha")

    // Switching to .codex agent must re-filter but must NOT auto-pop.
    vm.changeAgent(.agent(.codex))

    #expect(vm.projectDrillDown?.path == "/alpha")
    #expect(vm.projectDrillDown?.sessions.count == 1)
    #expect(vm.projectDrillDown?.sessions.first?.agent == .codex)
}

@Test @MainActor func testOpenProjectCapsSessionsAtTwenty() {
    let cache = CacheStore(dbPath: ":memory:")
    cache.insertMessages((1...21).map { idx in
        seedMessage(
            sessionId: "s\(idx)",
            projectPath: "/alpha",
            dedupKey: "d\(idx)",
            timestamp: Double(idx)
        )
    })
    let vm = WallViewModel(providers: [], cache: cache)
    vm.changeTab(.project)

    vm.openProjectSessions("/alpha")

    #expect(vm.projectDrillDown?.sessions.count == 20)
    #expect(vm.projectDrillDown?.sessions.first?.sessionId == "s21")
    #expect(vm.projectDrillDown?.sessions.last?.sessionId == "s2")
}
