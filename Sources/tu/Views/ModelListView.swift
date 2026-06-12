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
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(stats, id: \.model) { model in
                        modelRow(model, total: total)
                    }
                }
            }
            .frame(maxHeight: 300)
        }
    }

    private func modelRow(_ model: ModelUsage, total: Int) -> some View {
        let pct = total > 0 ? Double(model.totalTokens) / Double(total) : 0

        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)

                Text(model.friendlyName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Spacer()

                if model.costUSD > 0 {
                    Text(WallColors.formatCost(model.costUSD))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.green.opacity(0.8))
                }

                Text(WallColors.formatCount(model.totalTokens))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))

                Text(pct, format: .percent.precision(.fractionLength(1)))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
            }

            GeometryReader { geo in
                let barWidth = max(geo.size.width * pct, pct > 0 ? 3 : 0)
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(WallColors.levelColors[3])
                        .frame(width: barWidth, height: 6)
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 6)
            .padding(.leading, 20)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
