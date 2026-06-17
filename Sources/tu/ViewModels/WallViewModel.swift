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
    var selectedTimeRange: TimeRange = .lastThirtyDays
    var availableAgents: [Agent] = []
    var selectedTab: DisplayTab = .token
    var projectStats: [ProjectUsage] = []
    var modelStats: [ModelUsage] = []
    var hourlyData: [HourlyUsage] = []

    // Quota state — separate from token/project/model which derive from cache.db.
    var quotaByAgent: [QuotaAgent: SubscriptionQuota] = [:]
    var isLoadingQuota = false

    // Set at the end of refresh() after both refreshLocal and refreshQuotas
    // finish. Footer reads this for "Updated HH:mm:ss" display.
    var lastRefreshCompletedAt: Date?

    private var isRefreshingQuotas = false
    private var overallDateRange: (first: String, last: String)?
    private var cachedDailyUsage: (agent: AgentFilter, data: [String: DailyUsage])?

    private let providers: [any AgentProvider]
    private let builder = WallDataBuilder()
    private let cache: CacheStore
    private let fetchers: [any QuotaFetcher]
    private let quotaCache: QuotaCache

    init(
        providers: [any AgentProvider]? = nil,
        cache: CacheStore? = nil,
        fetchers: [any QuotaFetcher]? = nil,
        quotaCache: QuotaCache? = nil
    ) {
        self.providers = providers ?? [
            ClaudeCodeProvider(),
            CodexProvider(),
            OpenCodeProvider()
        ]
        self.cache = cache ?? CacheStore()
        self.fetchers = fetchers ?? [
            ClaudeQuotaFetcher(),
            CodexQuotaFetcher(),
            GLMQuotaFetcher(),
            KimiQuotaFetcher(),
            MiniMaxQuotaFetcher()
        ]
        self.quotaCache = quotaCache ?? QuotaCache()
        self.availableAgents = self.providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }
        // Load cached snapshots synchronously for instant cold-start display,
        // then refresh in the background.
        self.quotaByAgent = self.quotaCache.load()
        Task { await refreshQuotas() }
    }

    // Internal (not private) so tests can drive it directly with mock providers.
    func refreshLocal() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil

        availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

        // Per-provider do/catch so one provider throwing does not abort the
        // remaining providers or skip the final rebuilds. The last failing
        // provider's message wins; multi-provider failure is rare and the
        // message names the agent so the source is unambiguous.
        for provider in providers where availableAgents.contains(provider.agent) {
            let allFiles = provider.enumerateFiles()
            let changedFiles = cache.changedFiles(allFiles: allFiles, agent: provider.agent)
            let deletedFiles = cache.deletedFiles(allFiles: allFiles, agent: provider.agent)

            if changedFiles.isEmpty && deletedFiles.isEmpty { continue }

            do {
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
            } catch {
                errorMessage = friendlyMessage(for: error, agent: provider.agent)
            }
        }

        cachedDailyUsage = nil
        rebuildWallData()
        rebuildTabData()

        isLoading = false
    }

    private func friendlyMessage(for error: Error, agent: Agent) -> String {
        switch error {
        case is DecodingError:
            return "Failed to parse \(agent.displayName) logs"
        case is CocoaError:
            return "Could not read \(agent.displayName) log files"
        default:
            return error.localizedDescription
        }
    }

    func refresh() async {
        async let scan: Void = refreshLocal()
        async let quota: Void = refreshQuotas()
        _ = await (scan, quota)
        lastRefreshCompletedAt = Date()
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

    func changeTimeRange(_ range: TimeRange) {
        guard range != selectedTimeRange else { return }
        selectedTimeRange = range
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

    // Parallel fetch across all providers. Guards against re-entry (timer fires
    // while manual refresh is in flight, or user spams the refresh button) via
    // isRefreshingQuotas. Saves to QuotaCache exactly once after the TaskGroup
    // completes — never from per-fetcher completions.
    func refreshQuotas() async {
        guard !isRefreshingQuotas else { return }
        isRefreshingQuotas = true
        defer { isRefreshingQuotas = false }

        if quotaByAgent.isEmpty {
            isLoadingQuota = true
        }

        let fetcherSnapshots: [(QuotaAgent, SubscriptionQuota)] = await withTaskGroup(
            of: (QuotaAgent, SubscriptionQuota)?.self
        ) { group in
            for fetcher in self.fetchers {
                let fetcher = fetcher
                group.addTask { (fetcher.agent, await fetcher.fetch()) }
            }
            var results: [(QuotaAgent, SubscriptionQuota)] = []
            for await item in group {
                if let item { results.append(item) }
            }
            return results
        }

        var snapshot = quotaByAgent
        for (agent, quota) in fetcherSnapshots {
            snapshot[agent] = quota
        }
        quotaByAgent = snapshot
        await quotaCache.save(snapshot)
        isLoadingQuota = false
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
            overallDateRange = WallDataBuilder.weekWindow(weekCount: WallWindow.heatmapWeekCount)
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
        let bounds = selectedTimeRange.dateBounds()
        if selectedTab == .project {
            projectStats = cache.projectUsage(agent: agent, dateRange: bounds)
        }
        if selectedTab == .model {
            modelStats = cache.modelUsage(agent: agent, dateRange: bounds)
        }
    }
}
