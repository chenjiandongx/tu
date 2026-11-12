import SwiftUI

// Daily token-volume multi-line chart for the Model tab. Same canvas grammar
// as HourlyChartView (grid + ticks + hover line), but day-granular, one line
// per model, and x-span driven by the tab's Time picker. Tokens-only by
// design; legend/tooltip follow Grafana's list-mode panel styling.
struct ModelTrendChartView: View {
    let rows: [String: [ModelUsage]]
    let bounds: (start: String, end: String)?

    @State private var hoveredIndex: Int?
    @State private var tooltipWidth: CGFloat = 90

    // Margins mirror HourlyChartView so the two charts read as siblings; the
    // plot is taller (100 vs 80) — the Model tab has vertical room to spare.
    private static let chartWidth: CGFloat = 448
    private static let chartHeight: CGFloat = 100
    private static let leftMargin: CGFloat = 40
    private static let rightMargin: CGFloat = 8
    private static let topMargin: CGFloat = 4
    private static let bottomMargin: CGFloat = 16

    // 5 distinguishable model hues; gray is reserved for the rolled-up Other series.
    private static let palette: [Color] = [.blue, .orange, .teal, .purple, .pink, .gray]

    static func color(for seriesIndex: Int, isOther: Bool) -> Color {
        if isOther { return palette[palette.count - 1] }
        return palette[min(seriesIndex, palette.count - 2)]
    }

    var body: some View {
        let axis = ModelTrendBuilder.axisDays(bounds: bounds, rows: rows)
        let series = ModelTrendBuilder.series(rows: rows, axis: axis, metric: .totalTokens)
        // axisDays already collapses spans under 2 days; series is empty when
        // no model has rows in the window. Either way there is no chart.
        if !series.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Model daily trend")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                chartSurface(axis: axis, series: series)
                legend(series: series)
            }
            // Card mirrors DayDetailView's panel treatment so the chart reads
            // as a block distinct from the model list below. Padding 8 keeps
            // the fixed 448pt chart width inside the 464pt popover content area.
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
        }
    }

    // MARK: - Chart surface

    private func chartSurface(axis: [String], series: [ModelTrendSeries]) -> some View {
        let plotWidth = Self.chartWidth - Self.leftMargin - Self.rightMargin

        return ZStack(alignment: .topLeading) {
            chartCanvas(axis: axis, series: series)
                .frame(width: Self.chartWidth, height: Self.chartHeight)

            if let index = hoveredIndex, index < axis.count {
                let xStep = plotWidth / CGFloat(axis.count - 1)
                let xPos = Self.leftMargin + CGFloat(index) * xStep

                tooltipView(axis: axis, series: series, dayIndex: index)
                    .fixedSize()
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: TrendTooltipWidthKey.self, value: geo.size.width)
                    })
                    .onPreferenceChange(TrendTooltipWidthKey.self) { w in
                        tooltipWidth = w
                    }
                    .offset(x: clampedTooltipX(xPos: xPos), y: Self.topMargin - 22)
            }
        }
        .onContinuousHover { phase in
            let x: CGFloat
            switch phase {
            case .active(let location): x = location.x
            case .ended: hoveredIndex = nil; return
            }
            let xStep = plotWidth / CGFloat(axis.count - 1)
            let relX = x - Self.leftMargin
            guard relX >= -xStep / 2 && relX <= plotWidth + xStep / 2 else {
                hoveredIndex = nil
                return
            }
            hoveredIndex = max(0, min(axis.count - 1, Int(round(relX / xStep))))
        }
    }

    private func chartCanvas(axis: [String], series: [ModelTrendSeries]) -> some View {
        let plotWidth = Self.chartWidth - Self.leftMargin - Self.rightMargin
        let plotHeight = Self.chartHeight - Self.topMargin - Self.bottomMargin

        return Canvas { context, _ in
            let maxValue = max(series.flatMap { $0.values }.max() ?? 1, 1)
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

            for item in ModelTrendBuilder.xLabelPlan(dates: axis) {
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

    private func clampedTooltipX(xPos: CGFloat) -> CGFloat {
        let halfWidth = tooltipWidth / 2
        return max(0, min(xPos - halfWidth, Self.chartWidth - tooltipWidth))
    }

    // MARK: - Tooltip / legend

    // Grafana shared-crosshair tooltip: dark panel, date header, per-series
    // rows sorted by value, right-aligned mono values.
    private func tooltipView(axis: [String], series: [ModelTrendSeries], dayIndex: Int) -> some View {
        let entries = series.enumerated()
            .map { (si: $0.offset, series: $0.element, value: $0.element.values[dayIndex]) }
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }

        return VStack(alignment: .leading, spacing: 2) {
            Text(WallColors.formatTooltipDate(axis[dayIndex]))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 4) {
                    Capsule()
                        .fill(Self.color(for: entry.si, isOther: entry.series.isOther))
                        .frame(width: 7, height: 3)
                    Text(entry.series.name)
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.7))
                    // Fixed-width value column keeps the numbers vertically aligned.
                    Text(WallColors.formatCount(entry.value))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
    }

    // Grafana table-mode legend: one row per series (swatch, name, min/max/mean
    // over active days), right-aligned mono stat columns under a header row.
    private static let statColumnWidth: CGFloat = 46
    private static let swatchInset: CGFloat = 12  // swatch 8 + spacing 4
    private static let legendRowHeight: CGFloat = 14
    private static let legendRowSpacing: CGFloat = 2
    // Bounds the section so it never crowds out the model list below; extra
    // rows scroll (Grafana panel legends behave the same).
    private static let maxVisibleLegendRows = 4

    private static func legendViewportHeight(rowCount: Int) -> CGFloat {
        let visible = min(max(rowCount, 1), maxVisibleLegendRows)
        return CGFloat(visible) * legendRowHeight + CGFloat(visible - 1) * legendRowSpacing
    }

    private func legend(series: [ModelTrendSeries]) -> some View {
        VStack(alignment: .leading, spacing: Self.legendRowSpacing) {
            HStack(spacing: 4) {
                // Expands to full width so the stat headers trail flush right,
                // in the same fixed 46-4-46-4-46 layout as the value rows.
                Spacer(minLength: Self.swatchInset)
                Text("Min").frame(width: Self.statColumnWidth, alignment: .trailing)
                Text("Max").frame(width: Self.statColumnWidth, alignment: .trailing)
                Text("Mean").frame(width: Self.statColumnWidth, alignment: .trailing)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.legendRowHeight)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: Self.legendRowSpacing) {
                    ForEach(Array(series.enumerated()), id: \.element.name) { si, s in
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
                .font(.system(size: 9))
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(WallColors.formatCount(stats.min))
                .frame(width: Self.statColumnWidth, alignment: .trailing)
            Text(WallColors.formatCount(stats.max))
                .frame(width: Self.statColumnWidth, alignment: .trailing)
            Text(WallColors.formatCount(stats.mean))
                .frame(width: Self.statColumnWidth, alignment: .trailing)
        }
        .frame(height: Self.legendRowHeight)
        .font(.system(size: 9, design: .monospaced))
        .foregroundStyle(.secondary)
    }
}

private struct TrendTooltipWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 90
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private extension Text {
    func measure(in context: GraphicsContext) -> CGSize {
        let resolved = context.resolve(self)
        return resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
    }
}
