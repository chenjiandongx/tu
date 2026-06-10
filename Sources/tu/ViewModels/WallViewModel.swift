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
    var hourlyData: [HourlyUsage] = []
    private var hourlyCacheDate: String?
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
            rebuildTabData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func changeMetric(_ metric: Metric) {
        selectedMetric = metric
        hourlyCacheDate = nil
        rebuildWallData()
        loadHourlyData()
    }

    func changeAgent(_ filter: AgentFilter) {
        selectedAgent = filter
        hourlyCacheDate = nil
        rebuildWallData()
        rebuildTabData()
        loadHourlyData()
    }

    func changeTab(_ tab: DisplayTab) {
        selectedTab = tab
        rebuildTabData()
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
        loadHourlyData()
    }

    private func loadHourlyData() {
        guard let date = selectedDate, date != hourlyCacheDate else {
            if selectedDate == nil { hourlyData = [] }
            return
        }
        hourlyCacheDate = date
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        hourlyData = cache.getHourlyUsage(date: date, agent: agent)
    }

    private func rebuildTabData() {
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        if selectedTab == .project {
            projectStats = cache.getProjectUsage(agent: agent)
        }
        if selectedTab == .model {
            modelStats = cache.getModelUsage(agent: agent)
        }
    }
}
