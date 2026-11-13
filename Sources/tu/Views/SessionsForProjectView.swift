import AppKit
import SwiftUI

// Reports the session list's laid-out content height to the owning view so
// the scroll viewport can size to it up to its cap.
private struct SessionListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SessionsForProjectView: View {
    let projectPath: String
    let stats: [SessionSummary]
    let trendDaily: [String: Int]
    let trendBounds: (start: String, end: String)?
    let onBack: () -> Void

    // Session ID of the row whose ID was just copied; drives the transient
    // "Copied" swap on that row's trailing metrics.
    @State private var copiedSessionID: String?

    // Laid-out height of the session list content, reported via
    // SessionListHeightKey; 0 until the first content pass completes.
    @State private var sessionListHeight: CGFloat = 0
    private static let copiedIndicatorDuration = Duration.seconds(1.2)

    // Tooltip date-time uses full year + time; user's local tz since these are
    // session moments, not date-only ISO strings.
    private static let tooltipDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "EEE, MMM d, yyyy · HH:mm"
        return f
    }()

    // Inline start time on bottom meta line — local tz, 24h for compactness.
    private static let startTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        // No outer fixed frame: the pane sizes intrinsically from the header,
        // the trend card, and the fixed-height session scroll — the chart
        // makes the drill-down inherently taller than the project list, so
        // the old height-parity trick (drillDownRowCount) is gone.
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Button(action: onBack) {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .medium))
                        Text("Back")
                            .font(.system(size: 12))
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Text(ProjectUsage.disambiguatedName(projectPath))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 8)

            ProjectTrendChartView(daily: trendDaily, bounds: trendBounds)

            if stats.isEmpty {
                Text("No sessions in this range.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                // Viewport = measured content height up to the cap, then
                // scroll. A plain ScrollView is greedily tall and fixedSize
                // overflows a maxHeight frame (frames don't clip), so the
                // content height is measured and applied to the viewport.
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(stats) { session in
                            sessionRow(session)
                        }
                    }
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: SessionListHeightKey.self,
                                value: proxy.size.height
                            )
                        }
                    )
                }
                .frame(height: min(sessionListHeight, ProjectPaneLayout.drillDownMaxScrollHeight))
                .onPreferenceChange(SessionListHeightKey.self) { sessionListHeight = $0 }
            }
        }
    }

    private func sessionRow(_ session: SessionSummary) -> some View {
        let title = session.title
        let startedDate = Date(timeIntervalSince1970: session.startedAt)
        let modelSummary = modelSummaryText(session)
        let bottomMeta = bottomMetaText(session, startedDate: startedDate, modelSummary: modelSummary)
        let tooltip = tooltipText(session, startedDate: startedDate)

        return HStack(spacing: 6) {
            AgentIconImage(
                image: AgentIcon.images[session.agent],
                sfFallback: session.agent.icon,
                size: 14
            )
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                if let title {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("Session at \(Self.startTimeFormatter.string(from: startedDate))")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(.secondary)
                        .italic()
                }

                Text(bottomMeta)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            if copiedSessionID == session.id {
                // Same trailing footprint as the cost/tokens pair (50 + 2 + 68)
                // so the row doesn't shift while the indicator shows.
                HStack(spacing: 2) {
                    Image(systemName: "checkmark")
                    Text("Copied")
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .trailing)
            } else {
                HStack(spacing: 2) {
                    Text(WallColors.formatCost(session.costUSD))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)

                    Text(WallColors.formatCount(session.totalTokens))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 68, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { copySessionId(session) }
        .help(tooltip)
    }

    private func copySessionId(_ session: SessionSummary) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.sessionId, forType: .string)

        copiedSessionID = session.id
        Task {
            try? await Task.sleep(for: Self.copiedIndicatorDuration)
            // Guard against clearing a newer row's indicator.
            if copiedSessionID == session.id { copiedSessionID = nil }
        }
    }

    private func modelSummaryText(_ session: SessionSummary) -> String {
        guard let primary = session.models.first else { return "" }
        let friendly = ModelUsage.friendlyName(primary)
        guard session.isMultiModel else { return friendly }
        return "\(friendly) +\(session.models.count - 1)"
    }

    private func bottomMetaText(_ session: SessionSummary, startedDate: Date, modelSummary: String) -> String {
        let duration = Self.formatDuration(session.durationSeconds)
        if session.title != nil {
            let start = Self.startTimeFormatter.string(from: startedDate)
            return "\(start) · \(duration) · \(modelSummary)"
        }
        return "\(duration) · \(modelSummary)"
    }

    private func tooltipText(_ session: SessionSummary, startedDate: Date) -> String {
        let when = Self.tooltipDateFormatter.string(from: startedDate)
        let title = session.title ?? "Untitled"
        let models = session.models.map(ModelUsage.friendlyName).joined(separator: ", ")
        return "\(when) · \(title) · \(models) · \(session.projectPath)\nDouble-click to copy session ID"
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        if seconds <= 0 { return "—" }
        if seconds < 60 { return "\(Int(seconds))s" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 {
            let h = Int(seconds / 3600)
            let m = Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60)
            return "\(h)h \(m)m"
        }
        return "\(Int(seconds / 86400))d"
    }
}
