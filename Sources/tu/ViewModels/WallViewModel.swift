import Foundation
import Observation

@MainActor
@Observable
final class WallViewModel {
    var wallData: WallData?
    var isLoading = false
    var errorMessage: String?
    var selectedDate: String?
    var selectedMetric: Metric = .totalTokens
    var selectedAgent: AgentFilter = .all
    var availableAgents: [Agent] = []
    var selectedTab: DisplayTab = .token
    var projectStats: [ProjectUsage] = []
    var modelStats: [ModelUsage] = []
    private var overallDateRange: (first: String, last: String)?

    private let providers: [any AgentProvider]
    private let builder = WallDataBuilder()
    private let cache = CacheStore()

    init() {
        self.providers = [
            ClaudeCodeProvider(),
            CodexProvider(),
            OpenCodeProvider()
        ]
        self.availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }
    }

    func forceRefresh() async {
        cache.fullRebuild()
        await refresh()
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

            for provider in providers where availableAgents.contains(provider.agent) {
                let allFiles = provider.enumerateFiles()
                let changedFiles = cache.getChangedFiles(allFiles: allFiles, agent: provider.agent)
                let deletedFiles = cache.getDeletedFiles(allFiles: allFiles, agent: provider.agent)

                if changedFiles.isEmpty && deletedFiles.isEmpty { continue }

                let messages: [AssistantMessage]
                let fullReplace: Bool

                if let openCodeProvider = provider as? OpenCodeProvider,
                   let lastTime = cache.getLastScanTime(agent: .openCode) {
                    messages = try openCodeProvider.parseIncremental(since: lastTime)
                    fullReplace = false
                } else {
                    messages = try await provider.parseFiles(changedFiles)
                    fullReplace = true
                }

                cache.applyIncrementalUpdate(
                    changedFiles: changedFiles,
                    deletedFiles: deletedFiles,
                    newMessages: messages,
                    agent: provider.agent,
                    fullReplace: fullReplace
                )
            }

            rebuildWallData()
            if selectedTab == .project {
                rebuildProjectData()
            }
            if selectedTab == .model {
                rebuildModelData()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func changeMetric(_ metric: Metric) {
        selectedMetric = metric
        rebuildWallData()
    }

    func changeAgent(_ filter: AgentFilter) {
        selectedAgent = filter
        rebuildWallData()
        if selectedTab == .project {
            rebuildProjectData()
        }
        if selectedTab == .model {
            rebuildModelData()
        }
    }

    func changeTab(_ tab: DisplayTab) {
        selectedTab = tab
        if tab == .project {
            rebuildProjectData()
        }
        if tab == .model {
            rebuildModelData()
        }
    }

    private func rebuildWallData() {
        let dailyUsage: [String: DailyUsage]
        switch selectedAgent {
        case .all:
            dailyUsage = cache.getDailyUsageWithBreakdown()
        case .agent(let agent):
            dailyUsage = cache.getDailyUsage(agent: agent)
        }

        // Track the overall date range from "All" mode so individual agents use the same range
        if case .all = selectedAgent {
            let dates = dailyUsage.keys.sorted()
            if let first = dates.first, let last = dates.last {
                overallDateRange = (first, last)
            }
        }

        wallData = builder.build(dailyUsage: dailyUsage, metric: selectedMetric, dateRange: overallDateRange)
        if selectedDate == nil {
            selectedDate = wallData?.days.last(where: { $0.value > 0 })?.date
        }
    }

    private func rebuildProjectData() {
        switch selectedAgent {
        case .all:
            projectStats = cache.getProjectUsage(agent: nil)
        case .agent(let agent):
            projectStats = cache.getProjectUsage(agent: agent)
        }
    }

    private func rebuildModelData() {
        switch selectedAgent {
        case .all:
            modelStats = cache.getModelUsage(agent: nil)
        case .agent(let agent):
            modelStats = cache.getModelUsage(agent: agent)
        }
    }
}
