import SwiftUI

// Compact one-row-per-provider quota summary shown inline on the Token tab.
// Wrapped in a card background to visually separate from local token data.
// Hidden entirely when no provider has successful tier data.
struct QuotaSummaryView: View {
    @Environment(WallViewModel.self) private var vm

    var body: some View {
        let rows = QuotaAgent.allCases.compactMap { agent -> (QuotaAgent, SubscriptionQuota)? in
            guard let quota = vm.quotaByAgent[agent],
                  quota.success,
                  !quota.tiers.isEmpty
            else { return nil }
            return (agent, quota)
        }
        if !rows.isEmpty {
            VStack(spacing: 4) {
                header
                Divider()
                ForEach(rows, id: \.0) { agent, quota in
                    QuotaSummaryRow(agent: agent, quota: quota)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
        }
    }

    // Mirrors QuotaSummaryRow's column slots (name + [bar + % + cd] + [bar +
    // % + cd]). Each tier group uses .frame(maxWidth: .infinity) so the two
    // groups split the remaining row width equally — same flexible pattern as
    // dayDetail's tokenBreakdown, keeping the card flush with the popover
    // padding regardless of provider count.
    private var header: some View {
        HStack(spacing: 14) {
            Text("Quota Used")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            HStack(spacing: 6) {
                Text("5h")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Color.clear.frame(width: 28, height: 1)
                Color.clear.frame(width: 48, height: 1)
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                Text("7d")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Color.clear.frame(width: 28, height: 1)
                Color.clear.frame(width: 48, height: 1)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct QuotaSummaryRow: View {
    let agent: QuotaAgent
    let quota: SubscriptionQuota

    // GLM is the only provider that surfaces a plan level (Pro/Lite/Max) via
    // credentialMessage. Append it to the display name so the user can tell
    // which tier they're paying for.
    private var rowDisplayName: String {
        guard let msg = quota.credentialMessage, !msg.isEmpty else { return agent.displayName }
        return "\(agent.displayName) (\(msg.capitalized))"
    }

    private var fiveHourTier: QuotaTier? {
        quota.tiers.first { $0.name == QuotaTier.fiveHour }
    }

    // weekly_limit (Kimi/MiniMax/GLM) and seven_day (Claude/Codex) both render
    // in the 7d slot.
    private var weeklyTier: QuotaTier? {
        quota.tiers.first { $0.name == QuotaTier.weeklyLimit || $0.name == QuotaTier.sevenDay }
    }

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                iconView(size: 14)
                Text(rowDisplayName)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 88, alignment: .leading)
            tierColumn(fiveHourTier)
            tierColumn(weeklyTier)
        }
    }

    // SVG first (template-mode tint follows .foregroundStyle); SF Symbol fallback
    // covers providers that still point at the opencode placeholder (see
    // QuotaAgent.iconName TODOs) or where loadSVG fails for any reason.
    @ViewBuilder
    private func iconView(size: CGFloat) -> some View {
        if let img = AgentIcon.quotaImages[agent] {
            Image(nsImage: img)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: agent.sfSymbol)
                .font(.system(size: size))
                .frame(width: size, height: size)
        }
    }

    // One bar + percent + countdown slot. The empty case renders an
    // equally-wide Color.clear so the two tier columns stay aligned
    // across rows regardless of which tiers a provider surfaces.
    @ViewBuilder
    private func tierColumn(_ tier: QuotaTier?) -> some View {
        if let tier {
            HStack(spacing: 6) {
                progressBar(utilization: tier.utilization)
                    .frame(height: 8)
                Text(percent(tier.utilization))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .frame(width: 28, alignment: .trailing)
                resetCountdown(tier.resetsAt)
                    .frame(width: 48, alignment: .trailing)
            }
            .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    // ↻ icon + countdown, both secondary-colored. The icon disambiguates the
    // number as "time until reset" rather than elapsed usage time.
    private func resetCountdown(_ reset: Date?) -> some View {
        let cd = countdown(reset)
        return HStack(spacing: 2) {
            if !cd.isEmpty {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9))
                Text(cd)
                    .font(.system(size: 11, design: .monospaced))
            }
        }
        .foregroundStyle(.secondary)
    }

    // 35%-opacity fill + solid 2px trailing marker over a faint gray track.
    // Track opacity kept low so the bar's total length is visible without
    // competing with the fill or stranding the % number past empty gray.
    private func progressBar(utilization: Double) -> some View {
        GeometryReader { geo in
            let fraction = min(1.0, max(0.0, utilization / 100.0))
            let color = barColor(utilization)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.15))
                RoundedRectangle(cornerRadius: 2)
                    .fill(color.opacity(0.35))
                    .frame(width: max(2, geo.size.width * fraction), height: 8)
                    .overlay(alignment: .trailing) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color)
                            .frame(width: 2, height: 8)
                    }
            }
        }
    }

    // <70% green · 70-90% orange · ≥90% red.
    private func barColor(_ utilization: Double) -> Color {
        if utilization >= 90 { return .red }
        if utilization >= 70 { return .orange }
        return .green
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    private func countdown(_ reset: Date?) -> String {
        guard let reset else { return "" }
        let remaining = reset.timeIntervalSince(Date())
        if remaining <= 0 { return "" }
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours >= 24 {
            return "\(hours / 24)d\(hours % 24)h"
        }
        // Zero-pad minutes so trailing-aligned values line up across rows.
        if hours >= 1 {
            return "\(hours)h\(String(format: "%02d", minutes))m"
        }
        return "\(minutes)m"
    }
}
