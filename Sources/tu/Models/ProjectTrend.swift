import Foundation

/// Pure shaping for the project drill-down trend chart: sparse per-date
/// totals into one dense "Total" series. Axis and labels come from
/// `TrendAxis`. UI-free so every rule is unit-testable.
enum ProjectTrendBuilder {
    /// Dense zero-filled series over the axis; nil when no day is active —
    /// an all-zero line is noise, not a chart. Dates outside the axis are
    /// ignored.
    static func series(daily: [String: Int], axis: [String]) -> TrendSeries? {
        let values = axis.map { daily[$0] ?? 0 }
        guard values.contains(where: { $0 > 0 }) else { return nil }
        return TrendSeries(name: "Total", isOther: false, values: values)
    }
}
