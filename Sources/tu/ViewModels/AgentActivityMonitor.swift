import Foundation
import Observation

@MainActor
@Observable
final class AgentActivityMonitor {
    private(set) var isActive: Bool = false

    private let providers: [any AgentProvider]
    private var pollTask: Task<Void, Never>?

    init(providers: [any AgentProvider]? = nil) {
        self.providers = providers ?? [
            ClaudeCodeProvider(),
            CodexProvider(),
            OpenCodeProvider()
        ]
    }

    func startPolling(every interval: Duration = .seconds(10)) {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        let now = Int(Date.now.timeIntervalSince1970)
        let snapshot = providers
        isActive = await Self.anyWorking(providers: snapshot, now: now)
    }

    // Off-MainActor. The class's `providers` is a `let` of Sendable type, so the
    // snapshot captured by refresh() can be passed here safely.
    private nonisolated static func anyWorking(providers: [any AgentProvider], now: Int) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for provider in providers where provider.isAvailable {
                group.addTask {
                    let files = provider.enumerateFiles()
                    return ActiveSessionDetector.isWorking(files: files, now: now)
                }
            }
            var result = false
            for await working in group where working { result = true }
            return result
        }
    }
}
