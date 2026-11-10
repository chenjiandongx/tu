import SwiftUI

enum ModelPaneLayout {
    static let rowHeight: CGFloat = 28
    static let headerHeight: CGFloat = 24
    // Model rows are taller than project rows (28pt vs 25pt — two text lines
    // plus a 2pt progress bar), so the visible-count cap diverges from
    // ProjectPaneLayout. Sized to fit the all-time per-(agent, model) spread
    // without scrolling; the pane still scrolls past that instead of growing
    // the popover without bound.
    static let maxVisibleRows = 22

    static func listScrollHeight(rowCount: Int) -> CGFloat {
        rowHeight * CGFloat(min(max(rowCount, 1), maxVisibleRows))
    }

    static func listContentHeight(rowCount: Int) -> CGFloat {
        headerHeight + listScrollHeight(rowCount: rowCount)
    }
}

struct ModelListView: View {
    let stats: [ModelUsage]

    var body: some View {
        if stats.isEmpty {
            Text("No model data available.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
        } else {
            let total = stats.reduce(0) { $0 + $1.totalTokens }
            VStack(spacing: 2) {
                ListColumnHeader(icon: "cpu", title: "Model", showsCacheRate: true)
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(stats, id: \.model) { model in
                            modelRow(model, total: total)
                        }
                    }
                }
                .frame(height: ModelPaneLayout.listScrollHeight(rowCount: stats.count))
            }
            .frame(height: ModelPaneLayout.listContentHeight(rowCount: stats.count))
        }
    }

    private func modelRow(_ model: ModelUsage, total: Int) -> some View {
        let pct = total > 0 ? Double(model.totalTokens) / Double(total) : 0

        return HStack(spacing: 6) {
            Image(systemName: "cpu")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(model.friendlyName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)

                    Text("(\(pct, format: .percent.precision(.fractionLength(1))))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(WallColors.levelColors[2])
                        .frame(width: geo.size.width * pct, height: 2)
                }
                .frame(height: 2)
            }

            Spacer()

            HStack(spacing: 2) {
                if model.isPriced {
                    Text(WallColors.formatAmount(model.costUSD))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)
                } else {
                    Text("—")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .frame(width: 50, alignment: .trailing)
                        .help("No pricing data for this model")
                }

                Text(WallColors.formatHitRate(model.cacheHitRate))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
                    .help("Cache hit rate: cache reads over all prompt tokens")

                Text(WallColors.formatCount(model.totalTokens))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
