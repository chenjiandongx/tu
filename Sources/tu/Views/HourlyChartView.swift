import SwiftUI

struct HourlyChartView: View {
    let data: [HourlyUsage]
    let metric: Metric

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

        Canvas { context, _ in
            let values = fullData.map { $0.value(for: metric) }
            let maxValue = max(values.max() ?? 1, 1)
            let xStep = plotWidth / 23.0
            let yTickStride = niceTickStride(max: maxValue, targetCount: 3) as Int

            // Grid lines
            var y = yTickStride
            while y <= maxValue {
                let yPos = topMargin + plotHeight * (1.0 - CGFloat(y) / CGFloat(maxValue))
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: leftMargin, y: yPos))
                gridPath.addLine(to: CGPoint(x: chartWidth - rightMargin, y: yPos))
                context.stroke(gridPath, with: .color(Color.gray.opacity(0.3)), lineWidth: 0.5)

                let label = Text(formatTickLabel(y)).font(.system(size: 8)).foregroundStyle(.secondary)
                let labelSize = label.measure(in: context)
                context.draw(label, at: CGPoint(x: leftMargin - 4 - labelSize.width / 2, y: yPos))
                y += yTickStride
            }

            // Vertical grid + x-axis labels
            for h in [0, 6, 12, 18] {
                let xPos = leftMargin + CGFloat(h) * xStep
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
                let x = leftMargin + CGFloat(i) * xStep
                let y = topMargin + plotHeight * (1.0 - CGFloat(val) / CGFloat(maxValue))
                if i == 0 { areaPath.addLine(to: CGPoint(x: x, y: y)) }
                else { areaPath.addLine(to: CGPoint(x: x, y: y)) }
            }
            areaPath.addLine(to: CGPoint(x: leftMargin + 23.0 * xStep, y: topMargin + plotHeight))
            areaPath.closeSubpath()
            context.fill(areaPath, with: .color(.accentColor.opacity(0.12)))

            // Line
            var linePath = Path()
            for (i, val) in values.enumerated() {
                let x = leftMargin + CGFloat(i) * xStep
                let y = topMargin + plotHeight * (1.0 - CGFloat(val) / CGFloat(maxValue))
                if i == 0 { linePath.move(to: CGPoint(x: x, y: y)) }
                else { linePath.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(linePath, with: .color(.accentColor), lineWidth: 1.5)

            // Data point dots
            for (i, val) in values.enumerated() where val > 0 {
                let x = leftMargin + CGFloat(i) * xStep
                let y = topMargin + plotHeight * (1.0 - CGFloat(val) / CGFloat(maxValue))
                let dotRect = CGRect(x: x - 2, y: y - 2, width: 4, height: 4)
                context.fill(Circle().path(in: dotRect), with: .color(.accentColor))
            }
        }
        .frame(width: chartWidth, height: chartHeight)
    }

    private func niceTickStride(max maxValue: Int, targetCount: Int) -> Int {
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

    private func formatTickLabel(_ value: Int) -> String {
        if value >= 1_000_000 { return String(format: "%.0fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.0fK", Double(value) / 1_000) }
        return "\(value)"
    }
}

private extension Text {
    func measure(in context: GraphicsContext) -> CGSize {
        let resolved = context.resolve(self)
        return resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
    }
}
