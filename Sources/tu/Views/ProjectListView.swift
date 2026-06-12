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
            VStack(spacing: 2) {
                columnHeader
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(stats, id: \.projectPath) { project in
                            projectRow(project)
                        }
                    }
                }
                .frame(maxHeight: 288)
            }
            .frame(maxHeight: 300)
        }
    }

    private var columnHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.clear)
                .frame(width: 14)

            Text("Project")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 2) {
                Text("Cost")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)

                Text("Tokens")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }

    private var columnDivider: some View {
        RoundedRectangle(cornerRadius: 0.5)
            .fill(Color.secondary.opacity(0.3))
            .frame(width: 1, height: 10)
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
                Text(WallColors.formatCost(project.costUSD))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)

                Text(WallColors.formatCount(project.totalTokens))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
