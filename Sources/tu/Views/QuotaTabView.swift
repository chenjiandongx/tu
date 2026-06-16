import SwiftUI

struct QuotaTabView: View {
    @Environment(WallViewModel.self) private var vm

    var body: some View {
        if vm.isLoadingQuota && vm.quotaByAgent.isEmpty {
            Text("Loading quota…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 12)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(QuotaAgent.allCases, id: \.self) { agent in
                        if let quota = vm.quotaByAgent[agent], shouldShow(quota) {
                            QuotaProviderCard(agent: agent, quota: quota)
                        }
                    }
                    if !vm.quotaByAgent.isEmpty {
                        footer
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // Hide cards entirely for notFound/parseError — silent, not error cards.
    private func shouldShow(_ quota: SubscriptionQuota) -> Bool {
        switch quota.credentialStatus {
        case .notFound, .parseError: return false
        case .expired, .valid: return true
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let queriedAt = mostRecentQueriedAt() {
                Text(relativeTime(queriedAt))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await vm.refreshQuotas() }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9))
                    Text("Refresh")
                        .font(.system(size: 10))
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func mostRecentQueriedAt() -> Date? {
        vm.quotaByAgent.values.compactMap(\.queriedAt).max()
    }

    private func relativeTime(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "Updated just now" }
        let minutes = Int(interval / 60)
        if minutes < 60 { return "Updated \(minutes)m ago" }
        let hours = minutes / 60
        return "Updated \(hours)h ago"
    }
}

private struct QuotaProviderCard: View {
    let agent: QuotaAgent
    let quota: SubscriptionQuota

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            if !quota.success {
                errorMessage
            } else {
                ForEach(quota.tiers) { tier in
                    QuotaTierRow(tier: tier)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: agent.sfSymbol)
                .font(.system(size: 10))
                .frame(width: 14)
            Text(agent.displayName)
                .font(.system(size: 12, weight: .semibold))
            if let message = quota.credentialMessage, !message.isEmpty, quota.success {
                Text(message)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(statusEmoji)
                .font(.system(size: 11))
        }
    }

    private var errorMessage: some View {
        Text(quota.credentialMessage ?? "Unknown error")
            .font(.system(size: 10))
            .foregroundStyle(quota.credentialStatus == .expired ? .orange : .red)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusEmoji: String {
        guard quota.success, !quota.tiers.isEmpty else {
            return quota.credentialStatus == .expired ? "🟠" : "🔴"
        }
        let maxUtil = quota.tiers.map(\.utilization).max() ?? 0
        if maxUtil >= 90 { return "🔴" }
        if maxUtil >= 70 { return "🟠" }
        return "🟢"
    }
}

private struct QuotaTierRow: View {
    let tier: QuotaTier

    var body: some View {
        HStack(spacing: 6) {
            Text(tierLabel)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .leading)

            GeometryReader { geo in
                let fraction = min(1.0, max(0.0, tier.utilization / 100.0))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(.gray.opacity(0.25))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(barColor)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 8)

            Text(String(format: "%.0f%%", tier.utilization))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .frame(width: 32, alignment: .trailing)

            Text(countdown)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private var tierLabel: String {
        switch tier.name {
        case QuotaTier.fiveHour: "5h"
        case QuotaTier.sevenDay: "7d"
        case QuotaTier.weeklyLimit: "7d"
        default: tier.name
        }
    }

    private var barColor: Color {
        if tier.utilization >= 90 { return .red }
        if tier.utilization >= 70 { return .orange }
        return .green
    }

    private var countdown: String {
        guard let reset = tier.resetsAt else { return "" }
        let remaining = reset.timeIntervalSince(Date())
        if remaining <= 0 { return "" }
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours >= 24 {
            return "\(hours / 24)d\(hours % 24)h"
        }
        if hours >= 1 {
            return "\(hours)h\(minutes)m"
        }
        return "\(minutes)m"
    }
}
