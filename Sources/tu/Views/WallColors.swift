import SwiftUI

enum WallColors {
    static let levelColors: [Color] = [
        Color(red: 0.812, green: 0.824, blue: 0.839),
        Color(red: 0.608, green: 0.914, blue: 0.659),
        Color(red: 0.251, green: 0.769, blue: 0.388),
        Color(red: 0.188, green: 0.631, blue: 0.306),
        Color(red: 0.133, green: 0.431, blue: 0.224)
    ]

    // Intentionally locale-agnostic: token counts are technical metrics
    static func formatCount(_ n: Int) -> String {
        if n >= 1_000_000_000 { return String(format: "%.1fB", Double(n) / 1_000_000_000) }
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return "\(n)"
    }

    static func formatCost(_ usd: Double) -> String {
        if usd >= 1000 { return String(format: "$%.2f", usd) }
        if usd >= 1 { return String(format: "$%.2f", usd) }
        if usd >= 0.01 { return String(format: "$%.2f", usd) }
        if usd > 0 { return String(format: "$%.4f", usd) }
        return "$0.00"
    }
}
