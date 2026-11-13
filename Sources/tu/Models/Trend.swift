import Foundation

/// One drawable line in a daily trend chart. `values` is dense — one entry
/// per axis day, 0 where the series has no usage.
struct TrendSeries: Equatable, Sendable {
    let name: String
    let isOther: Bool
    let values: [Int]

    // Grafana-style legend stats over active days only (value > 0). Zero-fill
    // days are absence of data, not zero usage — counting them would collapse
    // min to 0 and drag mean down for intermittently-used series. Every
    // builder-produced series has ≥1 active day; the (0, 0, 0) fallback only
    // covers hand-constructed degenerate values.
    var activeDayStats: (min: Int, max: Int, mean: Int) {
        let active = values.filter { $0 > 0 }
        guard !active.isEmpty else { return (0, 0, 0) }
        let sum = active.reduce(0, +)
        return (active.min() ?? 0, active.max() ?? 0, Int((Double(sum) / Double(active.count)).rounded()))
    }
}

/// Positioned x-axis label produced by `TrendAxis.xLabelPlan`.
struct TrendXLabel: Equatable, Sendable {
    let index: Int
    let label: String
}

/// Dense-day axis and adaptive x-labels shared by the daily trend charts
/// (Model tab, project drill-down). UI-free so every rule is unit-testable.
enum TrendAxis {
    // Bounds the axis so a stray far-past row (clock skew, imported history)
    // can't stretch the chart into noise. Anchored at the end so the most
    // recent window is what survives the clamp.
    static let maxAxisDays = 730

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = FormatLocale.posix
        return f
    }()

    private static let calendar = Calendar(identifier: .gregorian)

    private static let monthNames = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]

    /// Dense `yyyy-MM-dd` axis from start to end inclusive. Nil bounds
    /// (`.allTime`) derive the span from the row dates themselves. Empty when
    /// the span is under 2 days — a one-point trend is not a chart. Takes the
    /// raw collection (callers pass `Dictionary.keys`) so bounded lookups
    /// don't pay for materializing a dates array the argument ignores.
    static func axisDays(bounds: (start: String, end: String)?, rowDates: some Collection<String>) -> [String] {
        let startKey: String
        let endKey: String
        if let bounds {
            startKey = bounds.start
            endKey = bounds.end
        } else {
            let keys = rowDates.sorted()
            guard keys.count >= 2, let first = keys.first, let last = keys.last else { return [] }
            startKey = first
            endKey = last
        }

        guard let start = formatter.date(from: startKey),
              let end = formatter.date(from: endKey), start <= end else { return [] }

        // Clamp to the most recent window before enumerating so the loop stays
        // bounded; the clamped span is always maxAxisDays ≥ 2.
        let windowStart = calendar.date(byAdding: .day, value: -(maxAxisDays - 1), to: end) ?? start
        let days = enumerate(from: max(start, windowStart), to: end)
        return days.count >= 2 ? days : []
    }

    /// Adaptive x-labels: one every `ceil(days / 13)` days as "M/d", or — once
    /// that stride gets too sparse to read as dates — first-of-month "MMM"
    /// labels thinned to ≤13, with the year appended on January.
    static func xLabelPlan(dates: [String]) -> [TrendXLabel] {
        let count = dates.count
        guard count >= 2 else { return [] }

        let stride = Int(ceil(Double(count) / 13.0))
        if stride <= 6 {
            return dates.indices
                .filter { $0 % stride == 0 }
                .map { TrendXLabel(index: $0, label: dayLabel(dates[$0])) }
        }

        var candidates: [Int] = []
        var lastMonth = ""
        for (i, date) in dates.enumerated() {
            let month = String(date.prefix(7))
            if month != lastMonth {
                candidates.append(i)
                lastMonth = month
            }
        }
        if candidates.count > 13 {
            let keep = Int(ceil(Double(candidates.count) / 13.0))
            candidates = candidates.enumerated().filter { $0.offset % keep == 0 }.map(\.element)
        }
        return candidates.map { TrendXLabel(index: $0, label: monthLabel(dates[$0])) }
    }

    private static func enumerate(from start: Date, to end: Date) -> [String] {
        var days: [String] = []
        var current = start
        while current <= end {
            days.append(formatter.string(from: current))
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return days
    }

    /// "2026-06-01" → "6/1". String ops, not a formatter — labels never round-trip through Date.
    private static func dayLabel(_ iso: String) -> String {
        let month = Int(iso.dropFirst(5).prefix(2)) ?? 0
        let day = Int(iso.suffix(2)) ?? 0
        return "\(month)/\(day)"
    }

    /// "2026-01-17" → "Jan 26" (year only on January — adjacent years stay distinguishable).
    private static func monthLabel(_ iso: String) -> String {
        let month = Int(iso.dropFirst(5).prefix(2)) ?? 0
        let name = (1...12).contains(month) ? monthNames[month - 1] : String(iso.prefix(7))
        if month == 1 {
            let year = iso.prefix(4).suffix(2)
            return "\(name) \(year)"
        }
        return String(name)
    }
}
