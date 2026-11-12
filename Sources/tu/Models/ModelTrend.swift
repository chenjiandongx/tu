import Foundation

/// One drawable line in the Model tab trend chart. `values` is dense — one
/// entry per axis day, 0 where the model has no usage.
struct ModelTrendSeries: Equatable, Sendable {
    let name: String
    let isOther: Bool
    let values: [Int]

    // Grafana-style legend stats over active days only (value > 0). Zero-fill
    // days are absence of data, not zero usage — counting them would collapse
    // min to 0 and drag mean down for intermittently-used models. Every series
    // built by ModelTrendBuilder has ≥1 active day; the (0, 0, 0) fallback
    // only covers hand-constructed degenerate values.
    var activeDayStats: (min: Int, max: Int, mean: Int) {
        let active = values.filter { $0 > 0 }
        guard !active.isEmpty else { return (0, 0, 0) }
        let sum = active.reduce(0, +)
        return (active.min() ?? 0, active.max() ?? 0, Int((Double(sum) / Double(active.count)).rounded()))
    }
}

/// Positioned x-axis label produced by ModelTrendBuilder.xLabelPlan.
struct ModelTrendXLabel: Equatable, Sendable {
    let index: Int
    let label: String
}

/// Pure shaping layer between the sparse per-(date, model) query result and
/// the trend chart's drawable inputs. UI-free so every rule is unit-testable.
enum ModelTrendBuilder {
    static let maxModelSeries = 5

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
    /// (`.allTime`) derive the span from the rows themselves. Empty when the
    /// span is under 2 days — a one-point trend is not a chart.
    static func axisDays(bounds: (start: String, end: String)?, rows: [String: [ModelUsage]]) -> [String] {
        let startKey: String
        let endKey: String
        if let bounds {
            startKey = bounds.start
            endKey = bounds.end
        } else {
            let keys = rows.keys.sorted()
            guard keys.count >= 2, let first = keys.first, let last = keys.last else { return [] }
            startKey = first
            endKey = last
        }

        guard let start = formatter.date(from: startKey),
              let end = formatter.date(from: endKey), start <= end else { return [] }

        // Clamp before enumerating so the loop itself stays bounded.
        if let clampedStart = calendar.date(byAdding: .day, value: -(maxAxisDays - 1), to: end),
           clampedStart > start {
            return enumerate(from: clampedStart, to: end)
        }
        let days = enumerate(from: start, to: end)
        return days.count >= 2 ? days : []
    }

    /// Top models by metric total as their own series, everything else rolled
    /// into a trailing "Other" series (omitted when nothing is left over).
    /// Sparse dates read as 0; rows outside the axis window are ignored.
    /// Series identity is the friendly name — raw variants that collapse to
    /// one display name (date suffixes, provider prefixes) merge into a
    /// single line instead of duplicating legend rows.
    static func series(rows: [String: [ModelUsage]], axis: [String], metric: Metric) -> [ModelTrendSeries] {
        guard !axis.isEmpty else { return [] }

        var totals = [String: Int]()
        var perModel = [String: [Int]]()
        for (dayIndex, date) in axis.enumerated() {
            for usage in rows[date] ?? [] {
                let value = usage.value(for: metric)
                let name = ModelUsage.friendlyName(usage.model)
                totals[name, default: 0] += value
                perModel[name, default: Array(repeating: 0, count: axis.count)][dayIndex] += value
            }
        }

        // Value desc, then key asc — deterministic ordering for equal totals.
        let ranked = totals.sorted {
            $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key)
        }

        var result = ranked.prefix(maxModelSeries).map { name, _ in
            ModelTrendSeries(name: name, isOther: false, values: perModel[name] ?? [])
        }
        let rest = ranked.dropFirst(maxModelSeries)
        if !rest.isEmpty {
            var other = Array(repeating: 0, count: axis.count)
            for (name, _) in rest {
                for (i, v) in (perModel[name] ?? []).enumerated() { other[i] += v }
            }
            result.append(ModelTrendSeries(name: "Other", isOther: true, values: other))
        }
        return result
    }

    /// Adaptive x-labels: one every `ceil(days / 13)` days as "M/d", or — once
    /// that stride gets too sparse to read as dates — first-of-month "MMM"
    /// labels thinned to ≤13, with the year appended on January.
    static func xLabelPlan(dates: [String]) -> [ModelTrendXLabel] {
        let count = dates.count
        guard count >= 2 else { return [] }

        let stride = Int(ceil(Double(count) / 13.0))
        if stride <= 6 {
            return dates.indices
                .filter { $0 % stride == 0 }
                .map { ModelTrendXLabel(index: $0, label: dayLabel(dates[$0])) }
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
        return candidates.map { ModelTrendXLabel(index: $0, label: monthLabel(dates[$0])) }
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
