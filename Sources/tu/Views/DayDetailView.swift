import SwiftUI

enum DayDetailLayout {
    // Fixed right-aligned columns (the ModelListView pattern): each width
    // covers the widest realistic value plus its dot at monospaced 11pt, so
    // gaps stay a uniform `columnSpacing` and the last column hugs the row
    // edge. Header-width-driven slot sizing replaced — it ragged the gaps
    // once "Cache(%)" outgrew its values.
    enum Column {
        case tokens
        case cacheRate
        case requests
        case cost

        var title: String {
            switch self {
            case .tokens: "Tokens"
            case .cacheRate: "Cache(%)"
            case .requests: "Reqs"
            case .cost: "Cost"
            }
        }

        var width: CGFloat {
            switch self {
            case .tokens: 60  // "9.99M" + dot
            case .cacheRate: 58  // "Cache(%)" header is the widest occupant
            case .requests: 44  // "9999" + dot
            case .cost: 58  // "$999.99" + dot
            }
        }
    }

    static let columnSpacing: CGFloat = 10
    static let breakdownRowHeight: CGFloat = 18
    static let breakdownSpacing: CGFloat = 2
    static let agentIconSize: CGFloat = 11
    static let breakdownIndent: CGFloat = 18
    static let treeRailColor = Color.secondary.opacity(0.4)
    // Bound expanded model groups so Hourly and Quota remain visible.
    static let maxVisibleBreakdownRows = 7

    static func breakdownHeight(rowCount: Int) -> CGFloat {
        let visibleRows = min(max(rowCount, 1), maxVisibleBreakdownRows)
        return breakdownRowHeight * CGFloat(visibleRows)
            + breakdownSpacing * CGFloat(max(visibleRows - 1, 0))
    }
}

// Detail panel for the selected heatmap day. Shows per-agent subtotals with
// expanded model rows, plus a token-type breakdown for a single agent.
struct DayDetailView: View {
    let day: WallDay
    let selectedAgent: AgentFilter
    let modelUsage: [Agent: [ModelUsage]]

    var body: some View {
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
                detailColumns(
                    tokens: day.usage.totalTokens, cacheRate: day.usage.cacheHitRate,
                    requests: day.usage.requestCount, cost: day.usage.costUSD
                )
            }

            Divider()

            breakdownScroll

            if case .agent = selectedAgent {
                tokenBreakdown(day.usage)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    private var breakdownRowCount: Int {
        switch selectedAgent {
        case .all:
            day.usage.perAgentBreakdown.keys.reduce(0) { count, agent in
                count + 1 + (modelUsage[agent]?.count ?? 0)
            }
        case .agent(let agent):
            1 + (modelUsage[agent]?.count ?? 0)
        }
    }

    @ViewBuilder
    private var breakdownScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DayDetailLayout.breakdownSpacing) {
                if case .all = selectedAgent {
                    ForEach(Array(day.usage.perAgentBreakdown.keys.sorted(by: { $0.rawValue < $1.rawValue })), id: \.rawValue) { agent in
                        if let usage = day.usage.perAgentBreakdown[agent] {
                            agentGroup(
                                agent: agent, tokens: usage.totalTokens,
                                cacheRate: usage.cacheHitRate,
                                requests: usage.requestCount, cost: usage.costUSD
                            )
                        }
                    }
                } else if case .agent(let agent) = selectedAgent {
                    agentGroup(
                        agent: agent, tokens: day.usage.totalTokens,
                        cacheRate: day.usage.cacheHitRate,
                        requests: day.usage.requestCount, cost: day.usage.costUSD
                    )
                }
            }
        }
        .frame(height: DayDetailLayout.breakdownHeight(rowCount: breakdownRowCount))
    }

    private func agentGroup(agent: Agent, tokens: Int, cacheRate: Double?, requests: Int, cost: Double) -> some View {
        let models = modelUsage[agent] ?? []
        return VStack(alignment: .leading, spacing: DayDetailLayout.breakdownSpacing) {
            agentRow(agent: agent, tokens: tokens, cacheRate: cacheRate, requests: requests, cost: cost)
            ForEach(models, id: \.model) { model in
                modelRow(model)
            }
        }
        .background(alignment: .topLeading) {
            if !models.isEmpty {
                let rowStride = DayDetailLayout.breakdownRowHeight + DayDetailLayout.breakdownSpacing
                let finalBranchY = DayDetailLayout.breakdownRowHeight + DayDetailLayout.breakdownSpacing
                    + CGFloat(models.count - 1) * rowStride + DayDetailLayout.breakdownRowHeight / 2
                let railX = DayDetailLayout.agentIconSize / 2
                Path { path in
                    path.move(to: CGPoint(
                        x: railX,
                        y: (DayDetailLayout.breakdownRowHeight + DayDetailLayout.agentIconSize) / 2
                    ))
                    path.addLine(to: CGPoint(x: railX, y: finalBranchY))
                }
                .stroke(DayDetailLayout.treeRailColor, lineWidth: 1)
            }
        }
    }

    private func agentRow(agent: Agent, tokens: Int, cacheRate: Double?, requests: Int, cost: Double) -> some View {
        HStack(spacing: 4) {
            AgentIconImage(image: AgentIcon.images[agent], sfFallback: agent.icon, size: DayDetailLayout.agentIconSize)
            Text(agent.displayName)
                .font(.system(size: 11))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: DayDetailLayout.breakdownRowHeight)
        .overlay(alignment: .trailing) {
            detailColumns(tokens: tokens, cacheRate: cacheRate, requests: requests, cost: cost)
        }
    }

    private func modelRow(_ model: ModelUsage) -> some View {
        HStack(spacing: 0) {
            Path { path in
                let branchY = DayDetailLayout.breakdownRowHeight / 2
                path.move(to: CGPoint(x: DayDetailLayout.agentIconSize / 2, y: branchY))
                path.addLine(to: CGPoint(x: DayDetailLayout.breakdownIndent - 5, y: branchY))
            }
            .stroke(DayDetailLayout.treeRailColor, lineWidth: 1)
            .frame(width: DayDetailLayout.breakdownIndent, height: DayDetailLayout.breakdownRowHeight)

            Text(model.friendlyName)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: DayDetailLayout.breakdownRowHeight)
        .overlay(alignment: .trailing) {
            detailColumns(
                tokens: model.totalTokens, cacheRate: model.cacheHitRate,
                requests: model.requestCount, cost: model.costUSD, unpriced: !model.isPriced
            )
        }
    }

    // Headers lead (anchoring each column's start); values trail (digit
    // alignment) — standard table style for mixed-width numeric columns.
    private func detailColumnHeaders() -> some View {
        HStack(spacing: DayDetailLayout.columnSpacing) {
            Text(DayDetailLayout.Column.tokens.title)
                .frame(width: DayDetailLayout.Column.tokens.width, alignment: .leading)
            Text(DayDetailLayout.Column.cacheRate.title)
                .frame(width: DayDetailLayout.Column.cacheRate.width, alignment: .leading)
            Text(DayDetailLayout.Column.requests.title)
                .frame(width: DayDetailLayout.Column.requests.width, alignment: .leading)
            Text(DayDetailLayout.Column.cost.title)
                .frame(width: DayDetailLayout.Column.cost.width, alignment: .leading)
        }
        .font(.system(size: 11, weight: .regular, design: .monospaced))
        .foregroundStyle(.secondary)
    }

    private func detailColumns(
        tokens: Int, cacheRate: Double?, requests: Int, cost: Double, unpriced: Bool = false
    ) -> some View {
        HStack(spacing: DayDetailLayout.columnSpacing) {
            HStack(spacing: 3) {
                Circle().fill(.teal).frame(width: 4, height: 4)
                Text(WallColors.formatCount(tokens))
            }
            .frame(width: DayDetailLayout.Column.tokens.width, alignment: .trailing)

            HStack(spacing: 3) {
                Circle().fill(.orange).frame(width: 4, height: 4)
                Text(WallColors.formatHitRate(cacheRate))
            }
            .frame(width: DayDetailLayout.Column.cacheRate.width, alignment: .trailing)

            HStack(spacing: 3) {
                Circle().fill(.indigo).frame(width: 4, height: 4)
                Text(WallColors.formatCount(requests))
            }
            .frame(width: DayDetailLayout.Column.requests.width, alignment: .trailing)

            HStack(spacing: 3) {
                Circle().fill(.purple).frame(width: 4, height: 4)
                if unpriced {
                    Text("—")
                        .help("No pricing data for this model")
                } else {
                    Text(WallColors.formatCost(cost))
                }
            }
            .frame(width: DayDetailLayout.Column.cost.width, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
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
