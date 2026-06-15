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
    private var overallDateRange: (first: String, last: String)?
    private var cachedDailyUsage: (agent: AgentFilter, data: [String: DailyUsage])?
    // Set by forceRefresh(); consumed at the top of each refresh cycle. Lets a
    // force-refresh that lands during an in-flight refresh trigger another full
    // cycle instead of being silently dropped by the isLoading guard.
    private var pendingFullRebuild = false

    private let providers: [any AgentProvider]
    private let builder = WallDataBuilder()
    private let cache: CacheStore

    init(providers: [any AgentProvider]? = nil, cache: CacheStore? = nil) {
        self.providers = providers ?? [
            ClaudeCodeProvider(),
            CodexProvider(),
            OpenCodeProvider()
        ]
        self.cache = cache ?? CacheStore()
        self.availableAgents = self.providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }
    }

    func forceRefresh() async {
        pendingFullRebuild = true
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true

        while true {
            if pendingFullRebuild {
                pendingFullRebuild = false
                cache.fullRebuild()
            }
            errorMessage = nil
            let start = ContinuousClock.now

            do {
                availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

                for provider in providers where availableAgents.contains(provider.agent) {
                    let allFiles = provider.enumerateFiles()
                    let changedFiles = cache.changedFiles(allFiles: allFiles, agent: provider.agent)
                    let deletedFiles = cache.deletedFiles(allFiles: allFiles, agent: provider.agent)

                    if changedFiles.isEmpty && deletedFiles.isEmpty { continue }

                    let messages: [AssistantMessage]
                    let fullReplace: Bool

                    if provider.supportsIncremental,
                       let lastTime = cache.lastScanTime(agent: provider.agent) {
                        messages = try provider.parseIncremental(since: lastTime)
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

                cachedDailyUsage = nil
                rebuildWallData()
                rebuildTabData()
            } catch {
                errorMessage = error.localizedDescription
            }

            let remaining = Duration.milliseconds(250) - (ContinuousClock.now - start)
            if remaining > .zero {
                try? await Task.sleep(for: remaining)
            }

            if !pendingFullRebuild { break }
        }

        isLoading = false
    }

    func changeMetric(_ metric: Metric) {
        selectedMetric = metric
        rebuildWallData()
    }

    func changeAgent(_ filter: AgentFilter) {
        selectedAgent = filter
        rebuildWallData()
        rebuildTabData()
    }

    func selectDate(_ date: String?) {
        selectedDate = date
        loadHourlyData()
    }

    func changeTab(_ tab: DisplayTab) {
        selectedTab = tab
        rebuildTabData()
    }

    private func rebuildWallData() {
        let dailyUsage: [String: DailyUsage]
        if let cached = cachedDailyUsage, cached.agent == selectedAgent {
            dailyUsage = cached.data
        } else {
            switch selectedAgent {
            case .all:
                dailyUsage = cache.dailyUsageWithBreakdown()
            case .agent(let agent):
                dailyUsage = cache.dailyUsage(agent: agent)
            }
            cachedDailyUsage = (selectedAgent, dailyUsage)
        }

        // overallDateRange is intentionally only updated for `.all`. When switching to
        // a specific agent, the previous `.all` window stays in use so the heatmap
        // width doesn't jump between agent selections.
        if case .all = selectedAgent {
            overallDateRange = WallDataBuilder.weekWindow(weekCount: 26)
        }

        wallData = builder.build(dailyUsage: dailyUsage, metric: selectedMetric, dateRange: overallDateRange)
        if selectedDate == nil {
            selectedDate = wallData?.days.last(where: { $0.value > 0 })?.date
        }
        loadHourlyData()
    }

    private func loadHourlyData() {
        guard let date = selectedDate else {
            hourlyData = []
            return
        }
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        hourlyData = cache.hourlyUsage(date: date, agent: agent)
    }

    private func rebuildTabData() {
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        if selectedTab == .project {
            projectStats = cache.projectUsage(agent: agent)
        }
        if selectedTab == .model {
            modelStats = cache.modelUsage(agent: agent)
        }
    }
}
