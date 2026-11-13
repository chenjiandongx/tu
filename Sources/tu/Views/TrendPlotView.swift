import AppKit
import SwiftUI

// Shared canvas plot for daily trend charts: grid + ticks + one line per
// series + Grafana-style shared-crosshair hover tooltip. Owns the geometry
// and palette so sibling charts (Model tab, project drill-down) render
// identically.
//
// Owns the hover state so mouse moves only re-render this canvas, never the
// enclosing chart (whose body re-runs the axis/series shaping).
struct TrendPlotView: View {
    // Margins mirror HourlyChartView so the charts read as siblings; the plot
    // is taller (110 vs 80) — the trend tabs have vertical room to spare.
    static let chartWidth: CGFloat = 448
    static let chartHeight: CGFloat = 110
    static let leftMargin: CGFloat = 40
    static let rightMargin: CGFloat = 8
    static let topMargin: CGFloat = 4
    static let bottomMargin: CGFloat = 16

    // 5 distinguishable hues; gray is reserved for the rolled-up Other series.
    static let palette: [Color] = [.blue, .orange, .teal, .purple, .pink, .gray]

    static func color(for seriesIndex: Int, isOther: Bool) -> Color {
        if isOther { return palette[palette.count - 1] }
        return palette[min(seriesIndex, palette.count - 2)]
    }

    let axis: [String]
    let series: [TrendSeries]
    let labelPlan: [TrendXLabel]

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

    private var plotWidth: CGFloat { Self.chartWidth - Self.leftMargin - Self.rightMargin }
    private var plotHeight: CGFloat { Self.chartHeight - Self.topMargin - Self.bottomMargin }

    var body: some View {
        ZStack(alignment: .topLeading) {
            canvas
                .frame(width: Self.chartWidth, height: Self.chartHeight)

            if let index = hoveredIndex, index < axis.count {
                let xStep = plotWidth / CGFloat(axis.count - 1)
                let xPos = Self.leftMargin + CGFloat(index) * xStep
                let entries = tooltipEntries(dayIndex: index)
                let width = Self.tooltipWidth(entries: entries, date: axis[index])

                tooltipView(date: axis[index], entries: entries)
                    .fixedSize()
                    .offset(
                        x: ChartAxisMath.clampedTooltipX(
                            xPos: xPos, width: width, chartWidth: Self.chartWidth
                        ),
                        y: Self.topMargin - 22
                    )
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                hoveredIndex = ChartAxisMath.hoveredIndex(
                    atX: location.x,
                    leftMargin: Self.leftMargin,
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
            let xForIndex = { (i: Int) -> CGFloat in Self.leftMargin + CGFloat(i) * xStep }
            let yForValue = { (v: Int) -> CGFloat in
                Self.topMargin + plotHeight * (1.0 - CGFloat(v) / CGFloat(maxValue))
            }

            let yTickStride = ChartAxisMath.niceTickStride(ceiling: maxValue, targetCount: 3)
            var y = yTickStride
            while y <= maxValue {
                let yPos = yForValue(y)
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: Self.leftMargin, y: yPos))
                gridPath.addLine(to: CGPoint(x: Self.chartWidth - Self.rightMargin, y: yPos))
                context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                let label = Text(WallColors.formatCount(y))
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
                let labelSize = label.measure(in: context)
                context.draw(label, at: CGPoint(x: Self.leftMargin - 4 - labelSize.width / 2, y: yPos))
                y += yTickStride
            }

            for item in labelPlan {
                let xPos = xForIndex(item.index)
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: xPos, y: Self.topMargin))
                gridPath.addLine(to: CGPoint(x: xPos, y: Self.topMargin + plotHeight))
                context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                let label = Text(item.label).font(.system(size: 8)).foregroundStyle(.secondary)
                context.draw(label, at: CGPoint(x: xPos, y: Self.topMargin + plotHeight + 8))
            }

            for (si, s) in series.enumerated() {
                var linePath = Path()
                for (i, v) in s.values.enumerated() {
                    let pt = CGPoint(x: xForIndex(i), y: yForValue(v))
                    if i == 0 { linePath.move(to: pt) } else { linePath.addLine(to: pt) }
                }
                context.stroke(linePath, with: .color(Self.color(for: si, isOther: s.isOther)), lineWidth: 1.5)
            }

            if let index = hoveredIndex, index < axis.count {
                let xPos = xForIndex(index)
                var hoverLine = Path()
                hoverLine.move(to: CGPoint(x: xPos, y: Self.topMargin))
                hoverLine.addLine(to: CGPoint(x: xPos, y: Self.topMargin + plotHeight))
                context.stroke(hoverLine, with: .color(.accentColor.opacity(0.4)), lineWidth: 1)

                for (si, s) in series.enumerated() where s.values[index] > 0 {
                    let yPos = yForValue(s.values[index])
                    let dotRect = CGRect(x: xPos - 3, y: yPos - 3, width: 6, height: 6)
                    context.fill(Circle().path(in: dotRect), with: .color(Self.color(for: si, isOther: s.isOther)))
                }
            }
        }
    }

    // MARK: - Tooltip

    private struct TooltipEntry {
        let si: Int
        let series: TrendSeries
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
                        .fill(Self.color(for: entry.si, isOther: entry.series.isOther))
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
