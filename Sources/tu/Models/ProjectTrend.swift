import Foundation

/// Pure shaping for the project drill-down trend chart: sparse per-date
/// totals into one dense "Total" series. Axis and labels come from
/// `TrendAxis`. UI-free so every rule is unit-testable.
enum ProjectTrendBuilder {
    static let seriesName = "Total"

    /// Dense zero-filled series over the axis; nil when no day is active —
    /// an all-zero line is noise, not a chart. Dates outside the axis are
    /// ignored (same rule as ModelTrendBuilder).
    static func series(daily: [String: Int], axis: [String]) -> TrendSeries? {
        guard !axis.isEmpty else { return nil }
        var values = Array(repeating: 0, count: axis.count)
        var active = false
        for (dayIndex, date) in axis.enumerated() {
            guard let total = daily[date], total > 0 else { continue }
            values[dayIndex] = total
            active = true
        }
        guard active else { return nil }
        return TrendSeries(name: seriesName, isOther: false, values: values)
    }
}
