import SwiftUI

enum WallColors {
    static let levelColors: [Color] = [
        Color(red: 0.812, green: 0.824, blue: 0.839),
        Color(red: 0.608, green: 0.914, blue: 0.659),
        Color(red: 0.251, green: 0.769, blue: 0.388),
        Color(red: 0.188, green: 0.631, blue: 0.306),
        Color(red: 0.133, green: 0.431, blue: 0.224)
    ]

    // GMT keeps date-only ISO strings stable across local time zones.
    private static let isoInFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = FormatLocale.posix
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let tooltipDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = FormatLocale.posix
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, MMM d, yyyy"
        return f
    }()

    // Intentionally locale-agnostic: token counts are technical metrics
    static func formatCount(_ n: Int) -> String {
        if n >= 1_000_000_000 { return String(format: "%.2fB", Double(n) / 1_000_000_000) }
        if n >= 1_000_000 { return String(format: "%.2fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.2fK", Double(n) / 1_000) }
        return "\(n)"
    }

    static func formatCost(_ usd: Double) -> String {
        String(format: "$%.2f", usd)
    }

    // Bare amount for table columns whose header carries the ($) unit.
    static func formatAmount(_ usd: Double) -> String {
        String(format: "%.2f", usd)
    }

    // Nil (no prompt tokens) renders as an em dash. Bare percentage points —
    // the column headers carry the (%) unit.
    static func formatHitRate(_ rate: Double?) -> String {
        guard let rate else { return "—" }
        return String(format: "%.2f", rate * 100)
    }

    static func formatTooltipDate(_ isoDate: String) -> String {
        guard let date = isoInFormatter.date(from: isoDate) else { return isoDate }
        return tooltipDateFormatter.string(from: date)
    }

    static func formatMetricValue(_ value: Int, metric: Metric) -> String {
        switch metric {
        case .totalTokens: "\(formatCount(value)) tokens"
        case .requestCount: "\(formatCount(value)) requests"
        case .cost: formatCost(Double(value) / 1_000_000)
        }
    }
}
