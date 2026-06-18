import SwiftUI

enum RefreshThrottle {
    static let windowReactivation: TimeInterval = 60  // seconds
}

struct MenuBarView: View {
    @Environment(WallViewModel.self) private var vm
    @Environment(\.openWindow) private var openWindow
    @State private var showCustomRangePopover = false
    @State private var lastRefreshAt: Date = .distantPast

    // Local timezone intentionally — refresh time is "wall clock when refresh
    // finished", not a parseable ISO string. Locale pinned to en_US_POSIX for
    // stable 24-hour format regardless of user region. (WallColors.isoInFormatter
    // uses GMT because it parses ISO date strings — different use case.)
    private static let refreshTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 8) {
            toolbarSection
            switch vm.selectedTab {
            case .activity:
                tokenTabContent
            case .project:
                ProjectListView(stats: vm.projectStats)
            case .model:
                ModelListView(stats: vm.modelStats)
            }
        }
        .padding(16)
        .frame(width: 480)
        .task {
            lastRefreshAt = Date()
            await vm.refresh()
        }
        // Window-reactivation refresh, throttled to 60s so cmd-tab binges
        // don't kick off repeated SQLite scans + 5-provider quota fetches.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            guard Date().timeIntervalSince(lastRefreshAt) > RefreshThrottle.windowReactivation else { return }
            lastRefreshAt = Date()
            Task { await vm.refresh() }
        }
    }

    // Two top-level statements (Picker + HStack) — @ViewBuilder required.
    @ViewBuilder
    private var toolbarSection: some View {
        Picker("Tab", selection: Binding(
            get: { vm.selectedTab },
            set: { vm.changeTab($0) }
        )) {
            ForEach(DisplayTab.allCases) { tab in
                Text(tab.displayName).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        HStack {
            if vm.availableAgents.count > 1 {
                Text("Agents:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                AgentPicker(
                    agents: vm.availableAgents,
                    selection: Binding(
                        get: { vm.selectedAgent },
                        set: { vm.changeAgent($0) }
                    )
                )
            }

            Spacer()

            if vm.selectedTab == .activity {
                Text("View:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                MetricPicker(
                    selection: Binding(
                        get: { vm.selectedMetric },
                        set: { vm.changeMetric($0) }
                    )
                )
            } else if vm.selectedTab == .project || vm.selectedTab == .model {
                Text("Time:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TimeRangePicker(
                    selection: Binding(
                        get: { vm.selectedTimeRange },
                        set: { vm.changeTimeRange($0) }
                    ),
                    onChooseCustom: { showCustomRangePopover = true }
                )
            }

            Button {
                Task { await vm.refresh() }
            } label: {
                Color.clear
                    .frame(width: 16, height: 16)
                    .overlay {
                        if vm.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
            }
            .buttonStyle(.plain)
        }
        .popover(isPresented: $showCustomRangePopover, arrowEdge: .top) {
            let initial = customRangeInitial()
            CustomRangePopover(
                initialStart: initial.start,
                initialEnd: initial.end,
                onApply: { s, e in
                    vm.changeTimeRange(.custom(start: s, end: e))
                    showCustomRangePopover = false
                },
                onCancel: { showCustomRangePopover = false }
            )
            .frame(width: 250)
            .padding(10)
        }
    }

    // Two top-level statements (if/else chain + QuotaSummaryView) — @ViewBuilder required.
    @ViewBuilder
    private var tokenTabContent: some View {
        if let data = vm.wallData, !data.days.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(summaryText(data.summary))
                    .font(.system(size: 12))
                Spacer()
                if let refreshed = vm.lastRefreshCompletedAt {
                    Text("Updated \(Self.refreshTimeFormatter.string(from: refreshed))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    monthLabels(days: data.days)

                    HStack(alignment: .top, spacing: 4) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("").frame(height: 15)
                            Text("Mon").font(.system(size: 9)).foregroundStyle(.secondary)
                            Text("").frame(height: 15)
                            Text("Wed").font(.system(size: 9)).foregroundStyle(.secondary)
                            Text("").frame(height: 15)
                            Text("Fri").font(.system(size: 9)).foregroundStyle(.secondary)
                            Text("").frame(height: 15)
                        }
                        .frame(width: 24)

                        HeatmapView(days: data.days, metric: vm.selectedMetric, selectedDate: Binding(
                            get: { vm.selectedDate },
                            set: { vm.selectDate($0) }
                        ))
                    }
                }
            }
            .scrollClipDisabled()
            if let selected = vm.selectedDate,
               let day = data.days.first(where: { $0.date == selected }) {
                dayDetail(day)
                if !vm.hourlyData.isEmpty {
                    HourlyChartView(data: vm.hourlyData, metric: vm.selectedMetric)
                        .id(vm.selectedDate)
                }
            }
        } else if let error = vm.errorMessage {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if !vm.isLoading {
            Text("No usage data found.\nSupported: Claude Code, Codex, OpenCode.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        QuotaSummaryView()

        Divider()

        HStack {
            Button {
                // LSUIElement apps don't auto-activate on openWindow; without
                // this, the new window is buried under whatever was frontmost.
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: SettingsWindow.id)
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Label("Quit", systemImage: "power")
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    // MARK: - Custom range popover initial values

    private func customRangeInitial() -> (start: Date, end: Date) {
        if case .custom(let s, let e) = vm.selectedTimeRange {
            return (s, e)
        }
        return TimeRange.defaultCustomRange
    }

    // MARK: - Summary

    private func summaryText(_ summary: UsageSummary) -> String {
        let base: String
        if vm.selectedMetric == .requestCount {
            base = "\(WallColors.formatCount(summary.totalRequests)) requests in last 30d"
        } else if vm.selectedMetric == .cost {
            base = "\(WallColors.formatCost(summary.totalCostUSD)) in last 30d"
        } else {
            base = "\(WallColors.formatCount(summary.totalTokens)) tokens in last 30d"
        }
        guard summary.currentStreak > 0 else { return base }
        return base + "  ·  Streak \(summary.currentStreak)d (Best \(summary.longestStreak)d)"
    }

    // MARK: - Month Labels

    private func monthLabels(days: [WallDay]) -> some View {
        let step: CGFloat = 16
        let labelWidth: CGFloat = 24 + 4 + 1
        let months = computeMonths(days: days)

        return ZStack(alignment: .topLeading) {
            ForEach(months, id: \.col) { month in
                Text(month.name)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .offset(x: labelWidth + CGFloat(month.col) * step, y: 4)
            }
        }
        .frame(height: 18, alignment: .topLeading)
    }

    private struct MonthLabel {
        let name: String
        let col: Int
    }

    private let englishMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private func computeMonths(days: [WallDay]) -> [MonthLabel] {
        var result: [MonthLabel] = []
        var lastMonth: String = ""
        var lastEmittedCol: Int = -10

        for (index, day) in days.enumerated() {
            guard index % 7 == 0 else { continue }
            let col = index / 7
            let month = String(day.date.prefix(7))
            guard month != lastMonth else { continue }
            lastMonth = month
            // Skip labels that would visually overlap the previous one
            // (column spacing is 16pt; "Dec" etc. render ~18pt wide at 9pt font).
            guard col - lastEmittedCol >= 3 else { continue }
            let mm = Int(day.date.dropFirst(5).prefix(2)) ?? 0
            let name = (mm >= 1 && mm <= 12) ? englishMonths[mm - 1] : month
            result.append(MonthLabel(name: name, col: col))
            lastEmittedCol = col
        }
        return result
    }

    // MARK: - Day Detail

    private func dayDetail(_ day: WallDay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            detailColumnHeaders()
                .frame(maxWidth: .infinity, alignment: .trailing)

            HStack(spacing: 4) {
                Text(day.date)
                    .font(.system(size: 11, weight: .medium))
                if day.usage.activeHours > 0 {
                    Text("(Active \(day.usage.activeHours)h)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                detailColumns(tokens: day.usage.totalTokens, requests: day.usage.requestCount, cost: day.usage.costUSD)
            }

            Divider()

            if case .all = vm.selectedAgent, !day.usage.perAgentBreakdown.isEmpty {
                ForEach(Array(day.usage.perAgentBreakdown.keys.sorted(by: { $0.rawValue < $1.rawValue })), id: \.rawValue) { agent in
                    if let agentUsage = day.usage.perAgentBreakdown[agent] {
                        HStack(spacing: 4) {
                            AgentIconImage(image: AgentIcon.images[agent], sfFallback: agent.icon, size: 11)
                            Text(agent.displayName)
                                .font(.system(size: 11))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .trailing) {
                            detailColumns(tokens: agentUsage.totalTokens, requests: agentUsage.requestCount, cost: agentUsage.costUSD)
                        }
                    }
                }
            } else {
                tokenBreakdown(day.usage)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    private func detailColumnHeaders() -> some View {
        HStack(spacing: 10) {
            colSlot("Tokens") { Text("Tokens") }
            colSlot("Reqs") { Text("Reqs") }
            colSlot("Cost") { Text("Cost") }
        }
        .font(.system(size: 11, weight: .regular, design: .monospaced))
        .foregroundStyle(.secondary)
    }

    private func detailColumns(tokens: Int, requests: Int, cost: Double) -> some View {
        HStack(spacing: 10) {
            colSlot("Tokens") {
                HStack(spacing: 3) {
                    Circle().fill(.teal).frame(width: 4, height: 4)
                    Text(WallColors.formatCount(tokens))
                }
            }
            colSlot("Reqs") {
                HStack(spacing: 3) {
                    Circle().fill(.indigo).frame(width: 4, height: 4)
                    Text(WallColors.formatCount(requests))
                }
            }
            colSlot("Cost") {
                HStack(spacing: 3) {
                    Circle().fill(.purple).frame(width: 4, height: 4)
                    Text(WallColors.formatCost(cost))
                }
            }
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
    }

    private func colSlot(_ header: String, content: () -> some View) -> some View {
        Text(header)
            .hidden()
            .padding(.trailing, 24)
            .overlay(alignment: .leading) { content() }
    }

    private func tokenBreakdown(_ usage: DailyUsage) -> some View {
        let cacheTotal = usage.cacheCreationTokens + usage.cacheReadTokens
        let items: [(String, Int, Color)] = [
            ("Input", usage.inputTokens, .teal),
            ("Output", usage.outputTokens, .blue),
            ("Cache", cacheTotal, .orange)
        ].filter { $0.1 > 0 }

        let maxVal = items.map(\.1).max() ?? 1

        return VStack(spacing: 3) {
            ForEach(items, id: \.0) { label, value, color in
                HStack(spacing: 6) {
                    Text(label)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .leading)

                    GeometryReader { geo in
                        let fraction = CGFloat(value) / CGFloat(maxVal)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color.opacity(0.35))
                            .frame(width: geo.size.width * fraction, height: 8)
                            .overlay(alignment: .trailing) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(color)
                                    .frame(width: 2, height: 8)
                            }
                    }
                    .frame(height: 8)

                    Text(WallColors.formatCount(value))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .frame(width: 42, alignment: .trailing)
                }
            }
        }
    }
}
