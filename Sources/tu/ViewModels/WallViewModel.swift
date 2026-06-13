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
        let start = ContinuousClock.now

        do {
            availableAgents = providers.filter { $0.isAvailable }.map(\.agent).sorted { $0.rawValue < $1.rawValue }

            for provider in providers where availableAgents.contains(provider.agent) {
                let allFiles = provider.enumerateFiles()
                let changedFiles = cache.getChangedFiles(allFiles: allFiles, agent: provider.agent)
                let deletedFiles = cache.getDeletedFiles(allFiles: allFiles, agent: provider.agent)

                if changedFiles.isEmpty && deletedFiles.isEmpty { continue }

                let messages: [AssistantMessage]
                let fullReplace: Bool

                if provider.supportsIncremental,
                   let lastTime = cache.getLastScanTime(agent: provider.agent) {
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

            rebuildWallData()
            rebuildTabData()
        } catch {
            errorMessage = error.localizedDescription
        }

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
        switch selectedAgent {
        case .all:
            dailyUsage = cache.getDailyUsageWithBreakdown()
        case .agent(let agent):
            dailyUsage = cache.getDailyUsage(agent: agent)
        }

        // Track the overall date range from "All" mode so individual agents use the same range.
        // Fixed rolling 24-week window (today's Sunday − 23 weeks → today). Older data scrolls off.
        if case .all = selectedAgent {
            overallDateRange = rollingWindowWeeks(24)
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
        hourlyData = cache.getHourlyUsage(date: date, agent: agent)
    }

    private static let iso8601DateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let gregorian = Calendar(identifier: .gregorian)

    /// Returns `(first, last)` where `last` is today and `first` is the Sunday
    /// that starts the week `weekCount - 1` weeks before today's week. This
    /// produces exactly `weekCount` columns with the rightmost being partial
    /// (today's week so far).
    private func rollingWindowWeeks(_ weekCount: Int) -> (first: String, last: String) {
        let today = Date.now
        let weekday = Self.gregorian.component(.weekday, from: today) // 1=Sunday
        let daysBackToSunday = weekday - 1
        guard let thisSunday = Self.gregorian.date(byAdding: .day, value: -daysBackToSunday, to: today),
              let windowStart = Self.gregorian.date(byAdding: .weekOfYear, value: -(weekCount - 1), to: thisSunday) else {
            let s = Self.iso8601DateFormatter.string(from: today)
            return (s, s)
        }
        return (Self.iso8601DateFormatter.string(from: windowStart),
                Self.iso8601DateFormatter.string(from: today))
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
