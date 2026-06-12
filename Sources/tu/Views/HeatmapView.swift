import SwiftUI

struct HeatmapView: View {
    let days: [WallDay]
    let metric: Metric
    @Binding var selectedDate: String?

    private let cellSize: CGFloat = 14
    private let step: CGFloat = 16
    private let inset: CGFloat = 2
    private let levelColors = WallColors.levelColors

    @State private var hoveredIndex: Int?
    @State private var tooltipSize: CGSize = .zero

    var body: some View {
        let weekCount = ceil(Double(days.count) / 7.0)
        let gridWidth = (CGFloat(weekCount) - 1) * step + cellSize
        let gridHeight: CGFloat = 6 * step + cellSize
        let width = gridWidth + inset * 2
        let height = gridHeight + inset * 2

        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for (index, day) in days.enumerated() {
                    let col = index / 7
                    let row = index % 7
                    let x = CGFloat(col) * step + inset
                    let y = CGFloat(row) * step + inset
                    let rect = CGRect(x: x, y: y, width: cellSize, height: cellSize)
                    let path = RoundedRectangle(cornerRadius: 2).path(in: rect)
                    context.fill(path, with: .color(levelColors[min(day.level, 4)]))
                }

                if let selected = selectedDate,
                   let idx = days.firstIndex(where: { $0.date == selected }) {
                    let col = idx / 7
                    let row = idx % 7
                    let x = CGFloat(col) * step + inset - 1
                    let y = CGFloat(row) * step + inset - 1
                    let selRect = CGRect(x: x, y: y, width: cellSize + 2, height: cellSize + 2)
                    let selPath = RoundedRectangle(cornerRadius: 3).path(in: selRect)
                    context.stroke(selPath, with: .color(.accentColor), lineWidth: 2)
                }
            }
            .frame(width: width, height: height)

            Color.clear
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .onTapGesture { location in handleTap(location) }
                .onHover { inside in if !inside { hoveredIndex = nil } }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hoveredIndex = indexAt(location)
                    case .ended:
                        hoveredIndex = nil
                    }
                }
        }
        .frame(width: width, height: height)
        .scrollClipDisabled()
        .overlay(alignment: .topLeading) {
            if let hi = hoveredIndex, hi < days.count {
                let day = days[hi]
                let col = hi / 7
                let row = hi % 7
                let cellCenterX = CGFloat(col) * step + inset + cellSize / 2
                let cellTopY = CGFloat(row) * step + inset

                // Clamp tooltip x to stay within the heatmap width
                let halfTooltip = tooltipSize.width / 2
                let clampedX = max(halfTooltip, min(cellCenterX, width - halfTooltip))
                let tooltipY = row == 0 ? cellTopY + cellSize + 4 : cellTopY - tooltipSize.height - 2

                Text("\(day.date): \(metric == .cost ? WallColors.formatCost(Double(day.value) / 1_000_000) : WallColors.formatCount(day.value))")
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(.regularMaterial)
                                .onAppear { tooltipSize = geo.size }
                                .onChange(of: day.date) { _, _ in tooltipSize = geo.size }
                        }
                    )
                    .shadow(color: .black.opacity(0.15), radius: 2)
                    .fixedSize()
                    .offset(x: clampedX - halfTooltip, y: tooltipY)
                    .allowsHitTesting(false)
            }
        }
    }

    private func indexAt(_ location: CGPoint) -> Int? {
        let col = Int((location.x - inset) / step)
        let row = Int((location.y - inset) / step)
        let index = col * 7 + row
        return (index >= 0 && index < days.count) ? index : nil
    }

    private func handleTap(_ location: CGPoint) {
        guard let index = indexAt(location) else { return }
        selectedDate = days[index].date
    }
}
