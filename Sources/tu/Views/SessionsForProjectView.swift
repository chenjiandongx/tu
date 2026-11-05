import AppKit
import SwiftUI

struct SessionsForProjectView: View {
    let projectPath: String
    let stats: [SessionSummary]
    let projectRowCount: Int
    let onBack: () -> Void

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
        let layoutRowCount = ProjectPaneLayout.drillDownRowCount(
            projectRowCount: projectRowCount,
            sessionRowCount: stats.count
        )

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

            if stats.isEmpty {
                Text("No sessions in this range.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(stats) { session in
                            sessionRow(session)
                        }
                    }
                }
                .frame(height: ProjectPaneLayout.scrollHeight(rowCount: layoutRowCount))
            }
        }
        .frame(height: ProjectPaneLayout.contentHeight(
            rowCount: layoutRowCount,
            chromeHeight: ProjectPaneLayout.sessionHeaderHeight
        ))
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
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { copySessionId(session) }
        .help(tooltip)
    }

    private func copySessionId(_ session: SessionSummary) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.sessionId, forType: .string)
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
        return "\(when) · \(title) · \(models) · \(session.projectPath)"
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
