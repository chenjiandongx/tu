import Foundation

// Shared axis math for the Canvas-drawn charts (hourly + model trend).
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
}
