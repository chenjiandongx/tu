import SwiftUI

enum ProjectPaneLayout {
    // rowHeight is calibrated to the rendered projectRow slot (text + padding
    // + LazyVStack spacing ≈ 25pt) so maxVisibleRows actually caps visible
    // rows. The legacy 28 left ~30% slack and let 16 rows peek through.
    static let rowHeight: CGFloat = 25
    static let projectHeaderHeight: CGFloat = 24
    // Fixed trailing slot for the drill-down chevron; the header mirrors the
    // same width so value columns stay aligned despite the extra column.
    static let chevronSlotWidth: CGFloat = 18
    static let sessionHeaderHeight: CGFloat = 22
    static let maxVisibleRows = 14

    static let maxContentHeight: CGFloat = projectHeaderHeight + maxScrollHeight

    static var maxScrollHeight: CGFloat {
        rowHeight * CGFloat(maxVisibleRows)
    }

    static func scrollHeight(rowCount: Int) -> CGFloat {
        rowHeight * CGFloat(min(max(rowCount, 1), maxVisibleRows))
    }

    // The drill-down viewport is fixed at the list-side cap rather than
    // scaling with session count: the popover window sizes to content, so a
    // per-count height made short-session projects collapse the whole pane.
    // Every project drills into the same-height pane; short lists leave the
    // space below empty.
    static let drillDownScrollHeight: CGFloat = maxScrollHeight

    static func contentHeight(rowCount: Int, chromeHeight: CGFloat) -> CGFloat {
        min(maxContentHeight, chromeHeight + scrollHeight(rowCount: rowCount))
    }

    static func listScrollHeight(rowCount: Int) -> CGFloat {
        scrollHeight(rowCount: rowCount)
    }

    static func listContentHeight(rowCount: Int) -> CGFloat {
        contentHeight(rowCount: rowCount, chromeHeight: projectHeaderHeight)
    }
}

struct ProjectListView: View {
    let stats: [ProjectUsage]
    let onTap: (ProjectUsage) -> Void

    var body: some View {
        if stats.isEmpty {
            Text("No project data available.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
        } else {
            VStack(spacing: 2) {
                ListColumnHeader(
                    icon: "folder.fill", title: "Project",
                    trailingSlotWidth: ProjectPaneLayout.chevronSlotWidth
                )
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(stats, id: \.projectPath) { project in
                            projectRow(project)
                        }
                    }
                }
                .frame(height: ProjectPaneLayout.listScrollHeight(rowCount: stats.count))
            }
            .frame(height: ProjectPaneLayout.listContentHeight(rowCount: stats.count))
        }
    }

    private func projectRow(_ project: ProjectUsage) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)

            Text(project.disambiguatedName)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            HStack(spacing: 2) {
                Text(WallColors.formatAmount(project.costUSD))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)

                Text(WallColors.formatCount(project.totalTokens))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: ProjectPaneLayout.chevronSlotWidth)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { onTap(project) }
    }
}
