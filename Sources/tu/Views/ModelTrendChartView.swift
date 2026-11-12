import AppKit
import SwiftUI

// Daily token-volume multi-line chart for the Model tab. Same canvas grammar
// as HourlyChartView (grid + ticks + hover line), but day-granular, one line
// per model, and x-span driven by the tab's Time picker. Tokens-only by
// design; legend/tooltip follow Grafana's panel styling.
struct ModelTrendChartView: View {
    let rows: [String: [ModelUsage]]
    let bounds: (start: String, end: String)?

    // Margins mirror HourlyChartView so the two charts read as siblings; the
    // plot is taller (110 vs 80) — the Model tab has vertical room to spare.
    static let chartWidth: CGFloat = 448
    static let chartHeight: CGFloat = 110
    static let leftMargin: CGFloat = 40
    static let rightMargin: CGFloat = 8
    static let topMargin: CGFloat = 4
    static let bottomMargin: CGFloat = 16

    // 5 distinguishable model hues; gray is reserved for the rolled-up Other series.
    static let palette: [Color] = [.blue, .orange, .teal, .purple, .pink, .gray]

    static func color(for seriesIndex: Int, isOther: Bool) -> Color {
        if isOther { return palette[palette.count - 1] }
        return palette[min(seriesIndex, palette.count - 2)]
    }

    var body: some View {
        let axis = ModelTrendBuilder.axisDays(bounds: bounds, rows: rows)
        let series = ModelTrendBuilder.series(rows: rows, axis: axis)
        // axisDays already collapses spans under 2 days; series is empty when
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
                    labelPlan: ModelTrendBuilder.xLabelPlan(dates: axis)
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

    private func legend(series: [ModelTrendSeries]) -> some View {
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
        .frame(width: Self.chartWidth, alignment: .leading)
    }

    private func legendRow(_ s: ModelTrendSeries, index: Int) -> some View {
        let stats = s.activeDayStats
        return HStack(spacing: 4) {
            Capsule()
                .fill(Self.color(for: index, isOther: s.isOther))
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

// MARK: - Plot

// Owns the hover state so mouse moves only re-render this canvas, never the
// enclosing chart (whose body re-runs the axis/series shaping).
private struct TrendPlotView: View {
    let axis: [String]
    let series: [ModelTrendSeries]
    let labelPlan: [ModelTrendXLabel]

    @State private var hoveredIndex: Int?

    // Grafana shared-crosshair tooltip: dark panel, date header, per-series
    // rows sorted by value, right-aligned mono values. The fixed-part sum is
    // shared with tooltipView's frames so restyling can't desync the estimate.
    private static let tooltipValueColumnWidth: CGFloat = 48
    private static let tooltipSwatchWidth: CGFloat = 7
    private static let tooltipHPadding: CGFloat = 6
    private static var tooltipFixedWidth: CGFloat {
        tooltipHPadding * 2 + tooltipSwatchWidth + 4 * 2 + tooltipValueColumnWidth
    }

    private var plotWidth: CGFloat { ModelTrendChartView.chartWidth - ModelTrendChartView.leftMargin - ModelTrendChartView.rightMargin }
    private var plotHeight: CGFloat { ModelTrendChartView.chartHeight - ModelTrendChartView.topMargin - ModelTrendChartView.bottomMargin }

    var body: some View {
        ZStack(alignment: .topLeading) {
            canvas
                .frame(width: ModelTrendChartView.chartWidth, height: ModelTrendChartView.chartHeight)

            if let index = hoveredIndex, index < axis.count {
                let xStep = plotWidth / CGFloat(axis.count - 1)
                let xPos = ModelTrendChartView.leftMargin + CGFloat(index) * xStep
                let entries = tooltipEntries(dayIndex: index)
                let width = Self.tooltipWidth(entries: entries, date: axis[index])

                tooltipView(date: axis[index], entries: entries)
                    .fixedSize()
                    .offset(
                        x: ChartAxisMath.clampedTooltipX(
                            xPos: xPos, width: width, chartWidth: ModelTrendChartView.chartWidth
                        ),
                        y: ModelTrendChartView.topMargin - 22
                    )
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                hoveredIndex = ChartAxisMath.hoveredIndex(
                    atX: location.x,
                    leftMargin: ModelTrendChartView.leftMargin,
                    plotWidth: plotWidth,
                    pointCount: axis.count
                )
            case .ended:
                hoveredIndex = nil
            }
        }
    }

    private var canvas: some View {
        Canvas { context, _ in
            let maxValue = max(series.map { $0.values.max() ?? 0 }.max() ?? 1, 1)
            // count-1 strides place the first/last days flush with the plot edges.
            let xStep = plotWidth / CGFloat(axis.count - 1)
            let xForIndex = { (i: Int) -> CGFloat in ModelTrendChartView.leftMargin + CGFloat(i) * xStep }
            let yForValue = { (v: Int) -> CGFloat in
                ModelTrendChartView.topMargin + plotHeight * (1.0 - CGFloat(v) / CGFloat(maxValue))
            }

            let yTickStride = ChartAxisMath.niceTickStride(ceiling: maxValue, targetCount: 3)
            var y = yTickStride
            while y <= maxValue {
                let yPos = yForValue(y)
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: ModelTrendChartView.leftMargin, y: yPos))
                gridPath.addLine(to: CGPoint(x: ModelTrendChartView.chartWidth - ModelTrendChartView.rightMargin, y: yPos))
                context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                let label = Text(WallColors.formatCount(y))
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
                let labelSize = label.measure(in: context)
                context.draw(label, at: CGPoint(x: ModelTrendChartView.leftMargin - 4 - labelSize.width / 2, y: yPos))
                y += yTickStride
            }

            for item in labelPlan {
                let xPos = xForIndex(item.index)
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: xPos, y: ModelTrendChartView.topMargin))
                gridPath.addLine(to: CGPoint(x: xPos, y: ModelTrendChartView.topMargin + plotHeight))
                context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                let label = Text(item.label).font(.system(size: 8)).foregroundStyle(.secondary)
                context.draw(label, at: CGPoint(x: xPos, y: ModelTrendChartView.topMargin + plotHeight + 8))
            }

            for (si, s) in series.enumerated() {
                var linePath = Path()
                for (i, v) in s.values.enumerated() {
                    let pt = CGPoint(x: xForIndex(i), y: yForValue(v))
                    if i == 0 { linePath.move(to: pt) } else { linePath.addLine(to: pt) }
                }
                context.stroke(linePath, with: .color(ModelTrendChartView.color(for: si, isOther: s.isOther)), lineWidth: 1.5)
            }

            if let index = hoveredIndex, index < axis.count {
                let xPos = xForIndex(index)
                var hoverLine = Path()
                hoverLine.move(to: CGPoint(x: xPos, y: ModelTrendChartView.topMargin))
                hoverLine.addLine(to: CGPoint(x: xPos, y: ModelTrendChartView.topMargin + plotHeight))
                context.stroke(hoverLine, with: .color(.accentColor.opacity(0.4)), lineWidth: 1)

                for (si, s) in series.enumerated() where s.values[index] > 0 {
                    let yPos = yForValue(s.values[index])
                    let dotRect = CGRect(x: xPos - 3, y: yPos - 3, width: 6, height: 6)
                    context.fill(Circle().path(in: dotRect), with: .color(ModelTrendChartView.color(for: si, isOther: s.isOther)))
                }
            }
        }
    }

    // MARK: - Tooltip

    private struct TooltipEntry {
        let si: Int
        let series: ModelTrendSeries
        let value: Int
    }

    private func tooltipEntries(dayIndex: Int) -> [TooltipEntry] {
        series.enumerated()
            .map { TooltipEntry(si: $0.offset, series: $0.element, value: $0.element.values[dayIndex]) }
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
    }

    // Tooltip rows vary with the hovered day (different active models), so an
    // async GeometryReader width lags one render behind during continuous
    // hover — enough for the popover window to clip the right edge. Measuring
    // synchronously keeps every render's clamp exact. +2 absorbs rounding vs
    // Text layout.
    private static func tooltipWidth(entries: [TooltipEntry], date: String) -> CGFloat {
        let nameFont = NSFont.systemFont(ofSize: 9)
        let headerFont = NSFont.systemFont(ofSize: 9, weight: .semibold)
        let widestRow = entries.map {
            ($0.series.name as NSString).size(withAttributes: [.font: nameFont]).width
        }.max() ?? 0
        let headerWidth = (WallColors.formatTooltipDate(date) as NSString)
            .size(withAttributes: [.font: headerFont]).width
        return max(widestRow + tooltipFixedWidth, headerWidth + tooltipHPadding * 2) + 2
    }

    private func tooltipView(date: String, entries: [TooltipEntry]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(WallColors.formatTooltipDate(date))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 4) {
                    Capsule()
                        .fill(ModelTrendChartView.color(for: entry.si, isOther: entry.series.isOther))
                        .frame(width: Self.tooltipSwatchWidth, height: 3)
                    Text(entry.series.name)
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.7))
                    // Fixed-width value column keeps the numbers vertically aligned.
                    Text(WallColors.formatCount(entry.value))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white)
                        .frame(width: Self.tooltipValueColumnWidth, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, Self.tooltipHPadding)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
    }
}
