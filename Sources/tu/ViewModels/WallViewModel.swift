import Foundation
import Observation
import os

@MainActor
@Observable
final class WallViewModel {
    static let logger = Logger(subsystem: "com.tu.app", category: "WallViewModel")
    private static let maxSessionsPerProject = 20

    var wallData: WallData?
    var isLoading = false
    var errorMessage: String?
    var selectedDate: String?
    var selectedMetric: Metric = .totalTokens
    var selectedAgent: AgentFilter = .all
    var selectedTimeRange: TimeRange = .lastThirtyDays
    var availableAgents: [Agent] = []
    var selectedTab: DisplayTab = .activity
    var projectStats: [ProjectUsage] = []
    var modelStats: [ModelUsage] = []
    var drilledProjectPath: String?
    private(set) var sessionsForProject: [SessionSummary] = []
    var hourlyData: [HourlyUsage] = []
    var receipt: UsageReceipt?
    // Receipt-tab filters. selectedModels = empty set means "all models".
    var availableModels: [(normalized: String, friendly: String)] = []
    var selectedModels: Set<String> = []

    // Quota state — separate from token/project/model which derive from cache.db.
    var quotaByAgent: [QuotaAgent: SubscriptionQuota] = [:]
    var isLoadingQuota = false

    // Set at the end of refresh() after both refreshLocal and refreshQuotas
    // finish. Footer reads this for "Updated HH:mm:ss" display.
    var lastRefreshCompletedAt: Date?

    // Pricing-refresh state. `pricingUpdatedAt` mirrors the App Support file's
    // mtime at init so cold-start shows the persisted last-refresh even before
    // the user clicks Refresh Now.
    var pricingUpdatedAt: Date? = PricingStore.shared.lastModified
    var pricingErrorMessage: String?
    var isRefreshingPricing = false

    private var isRefreshingQuotas = false
    private var overallDateRange: (first: String, last: String)?
    // Two caches so refreshPricing can invalidate just cost. Token rows stay
    // valid across price changes (only the multiplier changes). Both keyed by
    // agent filter — switching agents naturally misses both.
    private var cachedDailyRows: (agent: AgentFilter, data: [String: DailyUsage])?
    private var cachedDayCosts: (agent: AgentFilter, data: [String: [Agent: Double]])?

    private let providers: [any AgentProvider]
    private let builder = WallDataBuilder()
    private let cache: CacheStore
    private let fetchers: [any QuotaFetcher]

    init(
        providers: [any AgentProvider]? = nil,
        cache: CacheStore? = nil,
        fetchers: [any QuotaFetcher]? = nil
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
        self.availableAgents = self.providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }
        Task { await refreshQuotas() }
    }

    // Manual pricing refresh. One full pass: fetch → save → reload → invalidate
    // cost cache only → re-render. Token rows stay cached; cost map is recomputed
    // on next rebuildWallData. Short-circuits the cache invalidation + rebuild
    // when OpenRouter returned byte-identical pricing.
    func refreshPricing() async {
        guard !isRefreshingPricing else { return }
        isRefreshingPricing = true
        defer { isRefreshingPricing = false }
        pricingErrorMessage = nil
        do {
            guard let captured = try await PricingSyncer.shared.refresh() else {
                // Pricing unchanged — skip cache invalidation, rebuild, and
                // timestamp churn. UI keeps the prior "Last updated" value.
                return
            }
            cachedDayCosts = nil
            rebuildWallData()
            rebuildTabData()
            // Set timestamp last so it and the cost numbers render together.
            pricingUpdatedAt = captured
        } catch {
            pricingErrorMessage = error.localizedDescription
        }
    }

    // Internal (not private) so tests can drive it directly with mock providers.
    func refreshLocal() async {
        guard !isLoading else { return }
        let totalState = Signposts.begin("refreshLocal.total")
        defer { Signposts.end("refreshLocal.total", totalState) }

        isLoading = true
        errorMessage = nil

        availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

        // Per-provider do/catch so one provider throwing does not abort the
        // remaining providers or skip the final rebuilds. The last failing
        // provider's message wins; multi-provider failure is rare and the
        // message names the agent so the source is unambiguous.
        for provider in providers where availableAgents.contains(provider.agent) {
            let enumState = Signposts.begin("refreshLocal.enumerate")
            let messageFiles = provider.enumerateFiles()
            let metadataFiles = provider.enumerateSessionMetaFiles()
            let changedFiles = cache.changedFiles(allFiles: messageFiles, agent: provider.agent)
            let changedMetadataFiles = cache.changedFiles(allFiles: metadataFiles, agent: provider.agent)
            let deletedFiles = cache.deletedFiles(
                allFiles: messageFiles + metadataFiles,
                agent: provider.agent
            )
            Signposts.end("refreshLocal.enumerate", enumState)

            if changedFiles.isEmpty && changedMetadataFiles.isEmpty && deletedFiles.isEmpty { continue }

            // Deletions route through applyIncrementalUpdate so file_scan_log
            // stays in sync. A metadata-only delete (rare; Codex rotates rather
            // than removes) pays one redundant rebuildAggregates — cheaper than
            // tracking file-kind through the apply path.
            // extractedMeta is non-nil only when the merged parseFilesAndMeta
            // path ran, in which case the separate title scan below is skipped.
            var extractedMeta: [SessionMeta]?

            if !changedFiles.isEmpty || !deletedFiles.isEmpty {
                do {
                    let messages: [AssistantMessage]
                    let fullReplace: Bool

                    if provider.supportsIncremental,
                       let lastTime = cache.lastScanTime(agent: provider.agent) {
                        let parseState = Signposts.begin("refreshLocal.parse")
                        messages = try provider.parseIncremental(since: lastTime)
                        Signposts.end("refreshLocal.parse", parseState)
                        fullReplace = false
                    } else {
                        let parseState = Signposts.begin("refreshLocal.parse")
                        let result = try await provider.parseFilesAndMeta(
                            messageFiles: changedFiles,
                            metadataFiles: changedMetadataFiles
                        )
                        Signposts.end("refreshLocal.parse", parseState)
                        messages = result.messages
                        extractedMeta = result.meta
                        fullReplace = true
                    }

                    let writeState = Signposts.begin("refreshLocal.write")
                    cache.applyIncrementalUpdate(
                        changedFiles: changedFiles,
                        deletedFiles: deletedFiles,
                        newMessages: messages,
                        agent: provider.agent,
                        fullReplace: fullReplace
                    )
                    Signposts.end("refreshLocal.write", writeState)
                } catch {
                    errorMessage = friendlyMessage(for: error, agent: provider.agent)
                }
            }

            // Best-effort title extraction: skip the second file read when
            // parseFilesAndMeta already produced meta. Failure must not fail
            // the refresh or override the message parsing error.
            do {
                let meta: [SessionMeta]
                if let extractedMeta {
                    meta = extractedMeta
                } else {
                    let metaState = Signposts.begin("refreshLocal.meta")
                    meta = try await provider.parseSessionMeta(changedFiles + changedMetadataFiles)
                    Signposts.end("refreshLocal.meta", metaState)
                }
                if !meta.isEmpty {
                    cache.insertSessionMeta(meta)
                }
                cache.markFilesScanned(changedMetadataFiles, agent: provider.agent)
            } catch {
                Self.logger.warning("session_meta extraction failed for \(provider.agent.rawValue): \(error.localizedDescription)")
            }
        }

        // Tokens changed → both row cache and cost cache (cost = tokens × price)
        // are stale.
        cachedDailyRows = nil
        cachedDayCosts = nil
        let modelsState = Signposts.begin("refreshLocal.availableModels")
        availableModels = cache.availableModels()
        Signposts.end("refreshLocal.availableModels", modelsState)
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

    func changeModels(_ models: Set<String>) {
        selectedModels = models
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

    func openProjectSessions(_ path: String) {
        drilledProjectPath = path
        rebuildTabData()
    }

    func backToProjects() {
        drilledProjectPath = nil
        sessionsForProject = []
    }

    // Parallel fetch across all providers. Guards against re-entry (timer fires
    // while manual refresh is in flight, or user spams the refresh button) via
    // isRefreshingQuotas.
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
        isLoadingQuota = false
    }

    private func rebuildWallData() {
        // Token rows are price-independent — cache hit when agent filter
        // matches AND no file scan has invalidated.
        let rows: [String: DailyUsage]
        if let cached = cachedDailyRows, cached.agent == selectedAgent {
            rows = cached.data
        } else {
            let s = Signposts.begin("rebuildWallData.dailyRows")
            switch selectedAgent {
            case .all:
                rows = cache.dailyUsageRowsWithBreakdown()
            case .agent(let agent):
                rows = cache.dailyUsageRows(agent: agent)
            }
            Signposts.end("rebuildWallData.dailyRows", s)
            cachedDailyRows = (selectedAgent, rows)
        }

        // Per-(date, agent) cost is price-dependent — cache hit when agent
        // filter matches AND no price refresh / file scan has invalidated.
        let agentParam: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        let costs: [String: [Agent: Double]]
        if let cached = cachedDayCosts, cached.agent == selectedAgent {
            costs = cached.data
        } else {
            let s = Signposts.begin("rebuildWallData.perAgentDayCost")
            costs = cache.perAgentDayCost(agent: agentParam)
            Signposts.end("rebuildWallData.perAgentDayCost", s)
            cachedDayCosts = (selectedAgent, costs)
        }

        // Stamp into a copy so the rows cache stays pristine across re-renders.
        var dailyUsage = rows
        let s = Signposts.begin("rebuildWallData.stampCosts")
        cache.stampCosts(into: &dailyUsage, costs: costs, singleAgent: agentParam)
        Signposts.end("rebuildWallData.stampCosts", s)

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
            if let path = drilledProjectPath {
                // sessionUsage returns sorted-by-startedAt-desc; cap at the 20
                // most recent to bound the drill-down view height.
                let all = cache.sessionUsage(agent: agent, dateRange: bounds, projectPath: path)
                sessionsForProject = Array(all.prefix(Self.maxSessionsPerProject))
            } else {
                sessionsForProject = []
            }
        }
        if selectedTab == .model {
            modelStats = cache.modelUsage(agent: agent, dateRange: bounds)
        }
        if selectedTab == .receipt {
            // Receipt tab scopes by Model picker only — agent filter intentionally
            // absent so the receipt always spans all CLIs.
            let modelFilter = selectedModels.isEmpty ? nil : selectedModels
            receipt = cache.receiptData(dateRange: bounds, models: modelFilter)

            // Drop selected models that have no rows in the current bounds. If
            // every pick is stale, fall back to "all models" so the receipt
            // isn't blank.
            if let filter = modelFilter {
                let scoped = Set(receipt?.models.map(\.normalizedModel) ?? [])
                let pruned = filter.intersection(scoped)
                if pruned != filter {
                    selectedModels = pruned
                    if pruned.isEmpty {
                        receipt = cache.receiptData(dateRange: bounds, models: nil)
                    }
                }
            }
        }
    }
}
