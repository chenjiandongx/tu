import Foundation
import Observation

enum PollingInterval {
    static let idle: Duration = .seconds(15)
}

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
            OpenCodeProvider(),
            KimiCodeProvider(),
            ZCodeProvider(),
            DSHProvider(),
            AGYProvider()
        ]
        startPolling()
    }

    // Polling at 15s is tighter than the 30s detection window so overlapping
    // polls never miss a newly-active file. Values differ by design.
    func startPolling(every interval: Duration = PollingInterval.idle) {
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
        let next = await Self.anyWorking(providers: providers, now: now)
        guard isActive != next else { return }
        isActive = next
    }

    private nonisolated static func anyWorking(providers: [any AgentProvider], now: Int) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for provider in providers where provider.isAvailable {
                group.addTask {
                    provider.anyFileModifiedWithin(threshold: ActivityDetection.windowSeconds, now: now)
                }
            }
            for await working in group where working {
                group.cancelAll()
                return true
            }
            return false
        }
    }
}
