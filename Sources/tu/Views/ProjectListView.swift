import SwiftUI

struct ProjectListView: View {
    let stats: [ProjectUsage]

    var body: some View {
        if stats.isEmpty {
            Text("No project data available.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(stats, id: \.projectPath) { project in
                        projectRow(project)
                    }
                }
            }
            .frame(maxHeight: 300)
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

            if project.costUSD > 0 {
                Text(WallColors.formatCost(project.costUSD))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.green.opacity(0.8))
            }

            Text(WallColors.formatCount(project.totalTokens))
                .font(.system(size: 11, weight: .medium, design: .monospaced))

            Text("\(project.sessionCount) sess")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
