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

                if vm.selectedTab == .token {
                    Text("View:")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    MetricPicker(
                        selection: Binding(
                            get: { vm.selectedMetric },
                            set: { vm.changeMetric($0) }
                        )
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
                .contextMenu {
                    Button("Force Refresh") {
                        Task { await vm.forceRefresh() }
                    }
                }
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
                        if !vm.hourlyData.isEmpty && vm.selectedMetric != .sessionCount {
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
            } else if vm.selectedTab == .project {
                ProjectListView(stats: vm.projectStats)
            } else if vm.selectedTab == .model {
                ModelListView(stats: vm.modelStats)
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
        let base: String
        if vm.selectedMetric == .sessionCount {
            base = "\(summary.totalSessions) sessions in \(summary.activeDays) active days"
        } else if vm.selectedMetric == .requestCount {
            base = "\(summary.totalRequests) requests in \(summary.activeDays) active days"
        } else if vm.selectedMetric == .cost {
            base = "\(WallColors.formatCost(summary.totalCostUSD)) in \(summary.activeDays) active days"
        } else {
            base = "\(WallColors.formatCount(summary.totalTokens)) tokens in \(summary.activeDays) active days"
        }
        guard summary.currentStreak > 0 else { return base }
        return base + "  ·  Streak \(summary.currentStreak)d (Best \(summary.longestStreak)d)"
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

    // MARK: - Day Detail

    private func dayDetail(_ day: WallDay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Row 1: column headers
            HStack {
                Text("Tokens")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.clear)
                Spacer()
            }
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    Text("Tokens")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 70, alignment: .leading)
                    Text("Cost")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .leading)
                }
            }

            // Row 2: date + active + values with dots
            HStack(spacing: 4) {
                Text(day.date)
                    .font(.system(size: 12, weight: .semibold))
                if day.usage.activeHours > 0 {
                    Text("(Active \(day.usage.activeHours)h)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Circle().fill(Color.teal).frame(width: 6, height: 6)
                        Text(WallColors.formatCount(day.usage.totalTokens))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                    }
                    .frame(width: 70, alignment: .leading)
                    HStack(spacing: 4) {
                        Circle().fill(Color.orange).frame(width: 6, height: 6)
                        Text(WallColors.formatCost(day.usage.costUSD))
                            .font(.system(size: 10, design: .monospaced))
                    }
                    .frame(width: 52, alignment: .leading)
                }
            }

            Divider()

            if case .all = vm.selectedAgent, !day.usage.perAgentBreakdown.isEmpty {
                ForEach(Array(day.usage.perAgentBreakdown.keys.sorted(by: { $0.rawValue < $1.rawValue })), id: \.rawValue) { agent in
                    if let agentUsage = day.usage.perAgentBreakdown[agent] {
                        HStack(spacing: 8) {
                            Image(systemName: agent.icon)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            Text(agent.displayName)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .trailing) {
                            HStack(spacing: 0) {
                                HStack(spacing: 4) {
                                    Circle().fill(Color.teal).frame(width: 6, height: 6)
                                    Text(WallColors.formatCount(agentUsage.totalTokens))
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                }
                                .frame(width: 70, alignment: .leading)
                                HStack(spacing: 4) {
                                    Circle().fill(Color.orange).frame(width: 6, height: 6)
                                    Text(WallColors.formatCost(agentUsage.costUSD))
                                        .font(.system(size: 10, design: .monospaced))
                                }
                                .frame(width: 52, alignment: .leading)
                            }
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

    private func tokenBreakdown(_ usage: DailyUsage) -> some View {
        let cacheTotal = usage.cacheCreationTokens + usage.cacheReadTokens
        let items: [(String, Int, Color)] = [
            ("Input", usage.inputTokens, .teal),
            ("Output", usage.outputTokens, .blue),
            ("Cache", cacheTotal, .orange),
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

    private func tokenLabel(_ value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(value).font(.system(size: 10, weight: .medium, design: .monospaced))
        }
    }

}
