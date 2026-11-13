import SwiftUI

// Daily token-volume multi-line card for the Model tab: title, shared
// TrendPlotView, and a Grafana table-mode legend. Tokens-only by design;
// axis/series shaping lives in TrendAxis / ModelTrendBuilder.
struct ModelTrendChartView: View {
    let rows: [String: [ModelUsage]]
    let bounds: (start: String, end: String)?

    var body: some View {
        let axis = TrendAxis.axisDays(bounds: bounds, rowDates: Array(rows.keys))
        let series = ModelTrendBuilder.series(rows: rows, axis: axis)
        // TrendAxis already collapses spans under 2 days; series is empty when
        // no model has rows in the window. Either way there is no chart.
        // Shaping stays here (not in TrendPlotView) so hover moves can't
        // re-run it — the plot only invalidates its own canvas.
        if !series.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Model daily trend")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TrendPlotView(
                    axis: axis,
                    series: series,
                    labelPlan: TrendAxis.xLabelPlan(dates: axis)
                )
                Divider().opacity(0.5)
                legend(series: series)
            }
            // Card mirrors DayDetailView's panel treatment so the chart reads
            // as a block distinct from the model list below. Padding 8 keeps
            // the fixed 448pt chart width inside the 464pt popover content area.
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
        }
    }

    // MARK: - Legend

    // Grafana table-mode legend: one row per series (swatch, name, min/max/mean
    // over active days), right-aligned mono stat columns under a header row.
    private static let statColumnWidth: CGFloat = 46
    // Wider than the 4pt HStack spacing so the three stat columns read as
    // distinct columns rather than a run of numbers.
    private static let statColumnSpacing: CGFloat = 12
    private static let swatchInset: CGFloat = 12  // swatch 8 + spacing 4
    private static let legendRowHeight: CGFloat = 14
    private static let legendRowSpacing: CGFloat = 2
    // Bounds the section so it never crowds out the model list below; extra
    // rows scroll (Grafana panel legends behave the same).
    private static let maxVisibleLegendRows = 4

    private static func legendViewportHeight(rowCount: Int) -> CGFloat {
        let visible = min(rowCount, maxVisibleLegendRows)
        return CGFloat(visible) * legendRowHeight + CGFloat(visible - 1) * legendRowSpacing
    }

    private func legend(series: [TrendSeries]) -> some View {
        VStack(alignment: .leading, spacing: Self.legendRowSpacing) {
            HStack(spacing: 4) {
                // Expands to full width so the stat headers trail flush right,
                // mirroring the value rows' trailing stat-column layout.
                Spacer(minLength: Self.swatchInset)
                HStack(spacing: Self.statColumnSpacing) {
                    Text("Min").frame(width: Self.statColumnWidth, alignment: .trailing)
                    Text("Max").frame(width: Self.statColumnWidth, alignment: .trailing)
                    Text("Mean").frame(width: Self.statColumnWidth, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.legendRowHeight)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: Self.legendRowSpacing) {
                    // Offset id, not name: a raw model resolving to the display
                    // name "Other" must not collide with the rollup row's identity.
                    ForEach(Array(series.enumerated()), id: \.offset) { si, s in
                        legendRow(s, index: si)
                    }
                }
            }
            .frame(height: Self.legendViewportHeight(rowCount: series.count))
        }
        .frame(width: TrendPlotView.chartWidth, alignment: .leading)
    }

    private func legendRow(_ s: TrendSeries, index: Int) -> some View {
        let stats = s.activeDayStats
        return HStack(spacing: 4) {
            Capsule()
                .fill(TrendPlotView.color(for: index, isOther: s.isOther))
                .frame(width: 8, height: 3)
            Text(s.name)
                .font(.system(size: 10))
                .lineLimit(1)
            Spacer(minLength: 2)
            HStack(spacing: Self.statColumnSpacing) {
                Text(WallColors.formatCount(stats.min))
                    .frame(width: Self.statColumnWidth, alignment: .trailing)
                Text(WallColors.formatCount(stats.max))
                    .frame(width: Self.statColumnWidth, alignment: .trailing)
                Text(WallColors.formatCount(stats.mean))
                    .frame(width: Self.statColumnWidth, alignment: .trailing)
            }
        }
        .frame(height: Self.legendRowHeight)
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(.secondary)
    }
}
