import Foundation
import SwiftUI

// Shared axis math and text measuring for the Canvas-drawn charts
// (hourly + model trend).
enum ChartAxisMath {
    // Rounds raw stride to a "nice" 2/5/10 multiple of a power of ten so y-axis ticks land on human-friendly values.
    static func niceTickStride(ceiling maxValue: Int, targetCount: Int) -> Int {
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

    /// Maps a hover x-coordinate to the nearest point index, or nil when the
    /// cursor is more than half a stride outside the plot on either side.
    static func hoveredIndex(
        atX x: CGFloat, leftMargin: CGFloat, plotWidth: CGFloat, pointCount: Int
    ) -> Int? {
        let xStep = plotWidth / CGFloat(pointCount - 1)
        let relX = x - leftMargin
        guard relX >= -xStep / 2 && relX <= plotWidth + xStep / 2 else { return nil }
        return max(0, min(pointCount - 1, Int(round(relX / xStep))))
    }

    /// Centers a tooltip on xPos but keeps it inside [0, chartWidth].
    static func clampedTooltipX(xPos: CGFloat, width: CGFloat, chartWidth: CGFloat) -> CGFloat {
        max(0, min(xPos - width / 2, chartWidth - width))
    }
}

extension Text {
    func measure(in context: GraphicsContext) -> CGSize {
        let resolved = context.resolve(self)
        return resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
    }
}
