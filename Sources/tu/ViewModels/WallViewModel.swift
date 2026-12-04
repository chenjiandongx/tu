import Foundation
import Observation
import os

private struct ProviderError: Sendable {
    let message: String
}

/// Drill-down payload for the selected project. Replaced as a whole on every
/// rebuild and dropped to nil on exit, so the session list and the trend
/// chart can never show different projects' data — clearing them field by
/// field at each exit site was the invariant this type removes. `trendBounds`
/// is snapshotted with the query for the same reason as `modelTrendBounds`.
struct ProjectDrillDown {
    let path: String
    var sessions: [SessionSummary] = []
    var trendDaily: [String: Int] = [:]
    var trendBounds: (start: String, end: String)?
}

/// `@MainActor` observable driving all popover tabs. Two caches (tokens vs cost) so a price refresh invalidates only cost rows.
@MainActor
@Observable
final class WallViewModel {
    nonisolated static let logger = Logger(subsystem: "com.tu.app", category: "WallViewModel")
    // Bounds the drill-down list height — fits ~20 rows without scroll on the standard menubar popover height.
    private static let maxSessionsPerProject = 20

    var wallData: WallData?
    var isLoading = false
    var errorMessage: String?
    // Per-agent streak of consecutive failed refreshes; drives the ≥2 rule in
    // refreshLocal that keeps one-off failures out of the UI.
    private var consecutiveParseFailures: [Agent: Int] = [:]
    var selectedDate: String?
    var selectedMetric: Metric = .totalTokens
    var selectedAgent: AgentFilter = .all
    var selectedTimeRange: TimeRange = .lastThirtyDays
    var availableAgents: [Agent] = []
    var selectedTab: DisplayTab = .activity
    var projectStats: [ProjectUsage] = []
    var modelStats: [ModelUsage] = []
    // Sparse per-(date, model) rows feeding the Model tab trend chart; the
    // view shapes them into an axis + series. Bounds are snapshotted with the
    // query so the view can't re-derive a different window at render time
    // (a midnight rollover would append a phantom trailing day).
    var modelTrendRows: [String: [ModelUsage]] = [:]
    var modelTrendBounds: (start: String, end: String)?
    // Non-nil while the Projects tab is drilled into one project.
    private(set) var projectDrillDown: ProjectDrillDown?
    var hourlyData: [HourlyUsage] = []
    var selectedDayModelUsage: [Agent: [ModelUsage]] = [:]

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

    // Internal (not private) so reentrancy-guard tests can poll the flag
    // deterministically — same access level as isLoading for the same reason.
    var isRefreshingQuotas = false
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
            OpenCodeProvider(),
            KimiCodeProvider(),
            ZCodeProvider(),
            DSHProvider(),
            AGYProvider()
        ]
        self.cache = cache ?? CacheStore()
        self.fetchers = fetchers ?? [
            AGYQuotaFetcher(),
            ClaudeQuotaFetcher(),
            CodexQuotaFetcher(),
            GLMQuotaFetcher(),
            KimiQuotaFetcher(),
            MiniMaxQuotaFetcher(),
            OpenCodeQuotaFetcher()
        ]
        self.availableAgents = self.providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }
        Task { await refreshQuotas() }
    }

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

        isLoading = true
        errorMessage = nil

        availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

        let activeProviders = providers.filter { availableAgents.contains($0.agent) }
        await withTaskGroup(of: (Agent, ProviderError?).self) { group in
            for provider in activeProviders {
                group.addTask { [cache] in
                    (provider.agent, await Self.processProvider(provider, cache: cache))
                }
            }
            var failures: [(Agent, ProviderError)] = []
            for await (agent, err) in group {
                guard let err else {
                    consecutiveParseFailures[agent] = 0
                    continue
                }
                consecutiveParseFailures[agent, default: 0] += 1
                failures.append((agent, err))
            }
            // A single failed refresh is usually a CLI mid-write racing a read
            // (JSONL half-line, SQLite WAL lock, dsh's atomic rename) and self-
            // heals next cycle; only the same agent failing twice in a row is
            // surfaced, so transient first-open blips can't flash a red banner.
            if let persistent = failures.first(where: { (consecutiveParseFailures[$0.0] ?? 0) >= 2 }) {
                errorMessage = persistent.1.message
            }
        }

        cachedDailyRows = nil
        cachedDayCosts = nil
        rebuildWallData()
        rebuildTabData()

        isLoading = false
    }

    nonisolated private static func processProvider(
        _ provider: any AgentProvider,
        cache: CacheStore
    ) async -> ProviderError? {
        let messageFiles = provider.enumerateFiles()
        let metadataFiles = provider.enumerateSessionMetaFiles()
        let (changedFiles, changedMetadataFiles, deletedFiles) = cache.scanChanges(
            messageFiles: messageFiles,
            metadataFiles: metadataFiles,
            agent: provider.agent
        )

        if changedFiles.isEmpty && changedMetadataFiles.isEmpty && deletedFiles.isEmpty {
            return nil
        }

        var extractedMeta: [SessionMeta]?
        var parseError: Error?

        if !changedFiles.isEmpty || !deletedFiles.isEmpty {
            do {
                let messages: [AssistantMessage]
                let fullReplace: Bool

                if provider.supportsIncremental,
                   let lastTime = cache.lastScanTime(agent: provider.agent) {
                    messages = try provider.parseIncremental(since: lastTime)
                    fullReplace = false
                } else {
                    let result = try await provider.parseFilesAndMeta(
                        messageFiles: changedFiles,
                        metadataFiles: changedMetadataFiles
                    )
                    messages = result.messages
                    extractedMeta = result.meta
                    fullReplace = true
                }

                try cache.applyIncrementalUpdate(
                    changedFiles: changedFiles,
                    deletedFiles: deletedFiles,
                    newMessages: messages,
                    agent: provider.agent,
                    fullReplace: fullReplace
                )
            } catch {
                parseError = error
            }
        }

        do {
            let meta: [SessionMeta]
            if let extractedMeta {
                meta = extractedMeta
            } else {
                meta = try await provider.parseSessionMeta(changedFiles + changedMetadataFiles)
            }
            if !meta.isEmpty {
                cache.insertSessionMeta(meta)
            }
            cache.markFilesScanned(changedMetadataFiles, agent: provider.agent)
        } catch {
            logger.warning("session_meta extraction failed for \(provider.agent.rawValue): \(error.localizedDescription)")
        }

        if let parseError {
            let message = friendlyMessage(for: parseError, agent: provider.agent)
            // Persisted even when the UI swallows the blip — the only trace
            // of a transient failure once the next refresh succeeds.
            Self.logger.error("usage parse failed for \(provider.agent.rawValue): \(message)")
            return ProviderError(message: message)
        }
        return nil
    }

    nonisolated private static func friendlyMessage(for error: Error, agent: Agent) -> String {
        switch error {
        case is DecodingError:
            return "Failed to parse \(agent.displayName) logs"
        case is CocoaError:
            return "Could not read \(agent.displayName) log files"
        case let cacheError as CacheStoreError:
            return cacheError.errorDescription ?? "Cache write failed"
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
        loadSelectedDayData()
    }

    func changeTab(_ tab: DisplayTab) {
        selectedTab = tab
        // Returning to activity should land on today — user intent is "what
        // happened today", not "what happened on the day I last drilled into".
        if tab == .activity {
            selectDate(WallDataBuilder.todayString())
        }
        rebuildTabData()
    }

    // Forces a fresh Activity: today's date, no drilled-in project. Used on
    // popover open so reopening the menu bar icon always lands on Activity
    // regardless of what tab was visible when it closed. In-session tab taps
    // don't go through this reset, so drill state survives within a popover
    // session.
    func resetToActivityOnOpen() {
        selectedTab = .activity
        selectDate(WallDataBuilder.todayString())
        projectDrillDown = nil
    }

    func openProjectSessions(_ path: String) {
        projectDrillDown = ProjectDrillDown(path: path)
        rebuildTabData()
    }

    func backToProjects() {
        projectDrillDown = nil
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
            switch selectedAgent {
            case .all:
                rows = cache.dailyUsageRowsWithBreakdown()
            case .agent(let agent):
                rows = cache.dailyUsageRows(agent: agent)
            }
            cachedDailyRows = (selectedAgent, rows)
        }

        // Per-(date, agent) cost is price-dependent — cache hit when agent
        // filter matches AND no price refresh / file scan has invalidated.
        let agentParam: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        let costs: [String: [Agent: Double]]
        if let cached = cachedDayCosts, cached.agent == selectedAgent {
            costs = cached.data
        } else {
            costs = cache.perAgentDayCost(agent: agentParam)
            cachedDayCosts = (selectedAgent, costs)
        }

        // Stamp into a copy so the rows cache stays pristine across re-renders.
        var dailyUsage = rows
        cache.stampCosts(into: &dailyUsage, costs: costs, singleAgent: agentParam)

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
        loadSelectedDayData()
    }

    private func loadSelectedDayData() {
        guard let date = selectedDate else {
            hourlyData = []
            selectedDayModelUsage = [:]
            return
        }
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        hourlyData = cache.hourlyUsage(date: date, agent: agent)
        selectedDayModelUsage = cache.modelUsageByAgent(date: date, agent: agent)
    }

    private func rebuildTabData() {
        let agent: Agent? = if case .agent(let a) = selectedAgent { a } else { nil }
        let bounds = selectedTimeRange.dateBounds()
        if selectedTab == .project {
            projectStats = cache.projectUsage(agent: agent, dateRange: bounds)
            if let path = projectDrillDown?.path {
                // sessionUsage returns sorted-by-startedAt-desc; cap at the 20
                // most recent to bound the drill-down view height.
                let all = cache.sessionUsage(agent: agent, dateRange: bounds, projectPath: path)
                projectDrillDown = ProjectDrillDown(
                    path: path,
                    sessions: Array(all.prefix(Self.maxSessionsPerProject)),
                    trendDaily: cache.projectDailyUsage(agent: agent, dateRange: bounds, projectPath: path),
                    trendBounds: bounds
                )
            }
        }
        if selectedTab == .model {
            modelStats = cache.modelUsage(agent: agent, dateRange: bounds)
            modelTrendBounds = bounds
            modelTrendRows = cache.modelDailyUsage(agent: agent, dateRange: bounds)
        }
    }
}
