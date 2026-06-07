import SwiftUI

struct MenuBarView: View {
    @Environment(WallViewModel.self) private var vm

    var body: some View {
        VStack(spacing: 8) {
            // Tab picker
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

            // Controls row: agent segmented + metric picker + refresh (always visible)
            HStack {
                if vm.availableAgents.count > 1 {
                    Picker("Agent", selection: Binding(
                        get: { vm.selectedAgent },
                        set: { vm.changeAgent($0) }
                    )) {
                        Label("All", systemImage: "square.grid.2x2").tag(AgentFilter.all)
                        ForEach(vm.availableAgents) { agent in
                            Label {
                                Text(agent.displayName)
                            } icon: {
                                AgentIconView(agent: agent, size: 14)
                            }
                            .tag(AgentFilter.agent(agent))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                Spacer()

                if vm.selectedTab == .token {
                    Picker("Metric", selection: Binding(
                        get: { vm.selectedMetric },
                        set: { vm.changeMetric($0) }
                    )) {
                        ForEach(Metric.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .labelsHidden()
                    .buttonStyle(.plain)
                    .frame(width: 120)
                }

                Button {
                    Task { await vm.refresh() }
                } label: {
                    if vm.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.plain)
            }

            if vm.selectedTab == .token {
                if let data = vm.wallData, !data.days.isEmpty {
                    Text(summaryText(data.summary))
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)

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

                                HeatmapView(days: data.days, selectedDate: Binding(
                                    get: { vm.selectedDate },
                                    set: { vm.selectedDate = $0 }
                                ))
                            }
                        }
                    }
                    .scrollClipDisabled()
                    if let selected = vm.selectedDate,
                       let day = data.days.first(where: { $0.date == selected }) {
                        dayDetail(day)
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
            } else {
                ProjectListView(stats: vm.projectStats)
            }
        }
        .padding(16)
        .frame(width: 480)
        .task {
            await vm.refresh()
        }
    }

    // MARK: - Summary

    private func summaryText(_ summary: UsageSummary) -> String {
        if vm.selectedMetric == .sessionCount {
            return "\(summary.totalSessions) sessions in \(summary.activeDays) active days"
        }
        return "\(WallColors.formatCount(summary.totalTokens)) tokens in \(summary.activeDays) active days"
    }

    // MARK: - Month Labels

    private func monthLabels(days: [WallDay]) -> some View {
        let step: CGFloat = 16
        let labelWidth: CGFloat = 24 + 4 + 1
        let months = computeMonths(days: days)

        return Canvas { context, _ in
            for month in months {
                let x = labelWidth + CGFloat(month.col) * step
                let point = CGPoint(x: x, y: 10)
                context.draw(Text(month.name).font(.system(size: 9)).foregroundStyle(.secondary), at: point)
            }
        }
        .frame(height: 18)
    }

    private struct MonthLabel {
        let name: String
        let col: Int
    }

    private let englishMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private func computeMonths(days: [WallDay]) -> [MonthLabel] {
        var result: [MonthLabel] = []
        var seen = Set<String>()

        for (index, day) in days.enumerated() {
            let col = index / 7
            let month = String(day.date.prefix(7))
            if seen.insert(month).inserted {
                let mm = Int(day.date.dropFirst(5).prefix(2)) ?? 0
                let name = (mm >= 1 && mm <= 12) ? englishMonths[mm - 1] : month
                result.append(MonthLabel(name: name, col: col))
            }
        }
        return result
    }

    // MARK: - Day Detail (compact)

    private func dayDetail(_ day: WallDay) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(day.date).font(.system(size: 10, weight: .medium))
                Spacer()
                Text(formatMetric(day.value, metric: vm.selectedMetric))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }

            if case .all = vm.selectedAgent, !day.usage.perAgentBreakdown.isEmpty {
                ForEach(Array(day.usage.perAgentBreakdown.keys.sorted(by: { $0.rawValue < $1.rawValue })), id: \.rawValue) { agent in
                    if let agentUsage = day.usage.perAgentBreakdown[agent] {
                        HStack(spacing: 6) {
                            Image(systemName: agent.icon)
                                .font(.system(size: 7))
                                .foregroundStyle(.secondary)
                                .frame(width: 10)
                            Text(agent.displayName)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(WallColors.formatCount(agentUsage.totalTokens))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    label("In", WallColors.formatCount(day.usage.inputTokens))
                    label("Out", WallColors.formatCount(day.usage.outputTokens))
                    if day.usage.cacheCreationTokens + day.usage.cacheReadTokens > 0 {
                        label("Cache", WallColors.formatCount(day.usage.cacheCreationTokens + day.usage.cacheReadTokens))
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary.opacity(0.5)))
    }

    private func label(_ title: String, _ value: String) -> some View {
        HStack(spacing: 2) {
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 9, weight: .medium, design: .monospaced))
        }
    }

    // MARK: - Formatting

    private func formatMetric(_ value: Int, metric: Metric) -> String {
        if metric == .sessionCount { return "\(value) sessions" }
        return WallColors.formatCount(value) + " tokens"
    }
}
