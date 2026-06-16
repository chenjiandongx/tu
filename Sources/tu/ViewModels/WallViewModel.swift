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
    var selectedTimeRange: TimeRange = .allTime
    var availableAgents: [Agent] = []
    var selectedTab: DisplayTab = .token
    var projectStats: [ProjectUsage] = []
    var modelStats: [ModelUsage] = []
    var hourlyData: [HourlyUsage] = []

    // Quota state — separate from token/project/model which derive from cache.db.
    var quotaByAgent: [QuotaAgent: SubscriptionQuota] = [:]
    var isLoadingQuota = false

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

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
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

        // 250ms minimum refresh duration so the reload spinner doesn't flicker on sub-frame incremental updates.
        let remaining = Duration.milliseconds(250) - (ContinuousClock.now - start)
        if remaining > .zero {
            try? await Task.sleep(for: remaining)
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
        if tab == .quota {
            Task { await refreshStaleQuotas() }
        }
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

    func refreshQuotas(for agent: QuotaAgent) async {
        // Defer if a bulk refresh is in flight — its snapshot would overwrite
        // ours, losing this single-agent result.
        while isRefreshingQuotas {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let fetcher = fetchers.first(where: { $0.agent == agent }) else { return }
        let quota = await fetcher.fetch()
        quotaByAgent[agent] = quota
        await quotaCache.save(quotaByAgent)
    }

    private func refreshStaleQuotas() async {
        let now = Date()
        let stale = quotaByAgent.filter { _, q in
            guard let queriedAt = q.queriedAt else { return true }
            return now.timeIntervalSince(queriedAt) > 300
        }
        for (agent, _) in stale {
            await refreshQuotas(for: agent)
        }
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
            // 26 weeks ≈ 6-month rolling window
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
        let bounds = selectedTimeRange.dateBounds()
        if selectedTab == .project {
            projectStats = cache.projectUsage(agent: agent, dateRange: bounds)
        }
        if selectedTab == .model {
            modelStats = cache.modelUsage(agent: agent, dateRange: bounds)
        }
    }
}
