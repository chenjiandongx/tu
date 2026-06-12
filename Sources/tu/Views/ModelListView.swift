import SwiftUI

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
                columnHeader
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(stats, id: \.model) { model in
                            modelRow(model, total: total)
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
            Image(systemName: "cpu")
                .foregroundStyle(.clear)
                .frame(width: 14)

            Text("Model")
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
                        .fill(Color.accentColor.opacity(0.4))
                        .frame(width: geo.size.width * pct, height: 2)
                }
                .frame(height: 2)
            }

            Spacer()

            HStack(spacing: 2) {
                Text(WallColors.formatCost(model.costUSD))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)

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
