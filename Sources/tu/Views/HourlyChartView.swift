import SwiftUI

struct HourlyChartView: View {
    let data: [HourlyUsage]
    let metric: Metric

    @State private var hoveredHour: Int?
    @State private var tooltipWidth: CGFloat = 60

    private var fullData: [HourlyUsage] {
        var result = (0..<24).map { HourlyUsage.empty(hour: $0) }
        for item in data where item.hour >= 0 && item.hour < 24 {
            result[item.hour] = item
        }
        return result
    }

    private let chartWidth: CGFloat = 448
    private let chartHeight: CGFloat = 80
    private let leftMargin: CGFloat = 40
    private let rightMargin: CGFloat = 8
    private let topMargin: CGFloat = 4
    private let bottomMargin: CGFloat = 16

    var body: some View {
        let plotWidth = chartWidth - leftMargin - rightMargin
        let plotHeight = chartHeight - topMargin - bottomMargin

        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                let values = fullData.map { $0.value(for: metric) }
                let maxValue = max(values.max() ?? 1, 1)
                let xStep = plotWidth / 23.0
                let yTickStride = niceTickStride(ceiling: maxValue, targetCount: 3)

                let xForIndex = { (i: Int) -> CGFloat in leftMargin + CGFloat(i) * xStep }
                let yForValue = { (v: Int) -> CGFloat in topMargin + plotHeight * (1.0 - CGFloat(v) / CGFloat(maxValue)) }

                // Grid lines
                var y = yTickStride
                while y <= maxValue {
                    let yPos = yForValue(y)
                    var gridPath = Path()
                    gridPath.move(to: CGPoint(x: leftMargin, y: yPos))
                    gridPath.addLine(to: CGPoint(x: chartWidth - rightMargin, y: yPos))
                    context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                    let label = Text(metric == .cost ? WallColors.formatCost(Double(y) / 1_000_000) : WallColors.formatCount(y))
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                    let labelSize = label.measure(in: context)
                    context.draw(label, at: CGPoint(x: leftMargin - 4 - labelSize.width / 2, y: yPos))
                    y += yTickStride
                }

                // Vertical grid + x-axis labels
                for h in stride(from: 0, through: 22, by: 2) {
                    let xPos = xForIndex(h)
                    var gridPath = Path()
                    gridPath.move(to: CGPoint(x: xPos, y: topMargin))
                    gridPath.addLine(to: CGPoint(x: xPos, y: topMargin + plotHeight))
                    context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                    let label = Text("\(h)").font(.system(size: 8)).foregroundStyle(.secondary)
                    context.draw(label, at: CGPoint(x: xPos, y: topMargin + plotHeight + 8))
                }

                // Area fill
                var areaPath = Path()
                areaPath.move(to: CGPoint(x: leftMargin, y: topMargin + plotHeight))
                for (i, val) in values.enumerated() {
                    areaPath.addLine(to: CGPoint(x: xForIndex(i), y: yForValue(val)))
                }
                areaPath.addLine(to: CGPoint(x: xForIndex(23), y: topMargin + plotHeight))
                areaPath.closeSubpath()
                context.fill(areaPath, with: .color(.accentColor.opacity(0.12)))

                // Line
                var linePath = Path()
                for (i, val) in values.enumerated() {
                    let pt = CGPoint(x: xForIndex(i), y: yForValue(val))
                    if i == 0 { linePath.move(to: pt) } else { linePath.addLine(to: pt) }
                }
                context.stroke(linePath, with: .color(.accentColor), lineWidth: 1.5)

                // Data point dots
                for (i, val) in values.enumerated() where val > 0 {
                    let x = xForIndex(i)
                    let y = yForValue(val)
                    let dotRect = CGRect(x: x - 2, y: y - 2, width: 4, height: 4)
                    context.fill(Circle().path(in: dotRect), with: .color(.accentColor))
                }

                // Hover vertical line
                if let hour = hoveredHour {
                    let xPos = xForIndex(hour)
                    var hoverLine = Path()
                    hoverLine.move(to: CGPoint(x: xPos, y: topMargin))
                    hoverLine.addLine(to: CGPoint(x: xPos, y: topMargin + plotHeight))
                    context.stroke(hoverLine, with: .color(.accentColor.opacity(0.4)), lineWidth: 1)

                    let val = values[hour]
                    if val > 0 {
                        let yPos = yForValue(val)
                        let dotRect = CGRect(x: xPos - 3, y: yPos - 3, width: 6, height: 6)
                        context.fill(Circle().path(in: dotRect), with: .color(.accentColor))
                    }
                }
            }
            .frame(width: chartWidth, height: chartHeight)

            // Tooltip
            if let hour = hoveredHour {
                let value = fullData[hour].value(for: metric)
                let xStep = plotWidth / 23.0
                let xPos = leftMargin + CGFloat(hour) * xStep

                tooltipView(hour: hour, value: value)
                    .fixedSize()
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: TooltipWidthPreferenceKey.self, value: geo.size.width)
                    })
                    .onPreferenceChange(TooltipWidthPreferenceKey.self) { w in
                        tooltipWidth = w
                    }
                    .offset(x: clampedTooltipX(xPos: xPos, tooltipWidth: tooltipWidth), y: topMargin - 22)
            }
        }
        .onContinuousHover { phase in
            let x: CGFloat
            switch phase {
            case .active(let location): x = location.x
            case .ended: hoveredHour = nil; return
            }
            let xStep = plotWidth / 23.0
            let relX = x - leftMargin
            guard relX >= -xStep / 2 && relX <= plotWidth + xStep / 2 else {
                hoveredHour = nil
                return
            }
            let index = max(0, min(23, Int(round(relX / xStep))))
            hoveredHour = index
        }
    }

    private func clampedTooltipX(xPos: CGFloat, tooltipWidth: CGFloat) -> CGFloat {
        let halfWidth = tooltipWidth / 2
        return max(0, min(xPos - halfWidth, chartWidth - tooltipWidth))
    }

    private func tooltipView(hour: Int, value: Int) -> some View {
        let formatted = metric == .cost ? WallColors.formatCost(Double(value) / 1_000_000) : WallColors.formatCount(value)
        return Text("\(hour):00  \(formatted)")
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func niceTickStride(ceiling maxValue: Int, targetCount: Int) -> Int {
        guard maxValue > 0 else { return 1 }
        let raw = maxValue / targetCount
        if raw <= 0 { return 1 }
        let magnitude = Int(pow(10.0, Double(Int(log10(Double(raw))))))
        let normalized = raw / magnitude
        let nice: Int
        switch normalized {
        case ..<2: nice = 2
        case ..<5: nice = 5
        default: nice = 10
        }
        return max(nice * magnitude, 1)
    }
}

private struct TooltipWidthPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 60
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private extension Text {
    func measure(in context: GraphicsContext) -> CGSize {
        let resolved = context.resolve(self)
        return resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
    }
}
