import Foundation

/// Pure shaping layer between the sparse per-(date, model) query result and
/// the Model tab trend chart's series input. Axis and x-labels come from
/// `TrendAxis`. UI-free so every rule is unit-testable.
enum ModelTrendBuilder {
    static let maxModelSeries = 5

    /// Top models by token total as their own series, everything else rolled
    /// into a trailing "Other" series (omitted when nothing is left over).
    /// Sparse dates read as 0; rows outside the axis window are ignored.
    /// Series identity is the friendly name — raw variants that collapse to
    /// one display name (date suffixes, provider prefixes) merge into a
    /// single line instead of duplicating legend rows.
    static func series(rows: [String: [ModelUsage]], axis: [String]) -> [TrendSeries] {
        guard !axis.isEmpty else { return [] }

        var perModel = [String: [Int]]()
        for (dayIndex, date) in axis.enumerated() {
            for usage in rows[date] ?? [] {
                let name = ModelUsage.friendlyName(usage.model)
                perModel[name, default: Array(repeating: 0, count: axis.count)][dayIndex]
                    += usage.value(for: .totalTokens)
            }
        }

        // Total desc, then name asc — deterministic ordering for equal totals.
        var ranked = perModel.map { (name: $0.key, total: $0.value.reduce(0, +), values: $0.value) }
        ranked.sort { $0.total > $1.total || ($0.total == $1.total && $0.name < $1.name) }

        var result = ranked.prefix(maxModelSeries).map {
            TrendSeries(name: $0.name, isOther: false, values: $0.values)
        }
        let rest = ranked.dropFirst(maxModelSeries)
        if !rest.isEmpty {
            var other = Array(repeating: 0, count: axis.count)
            for entry in rest {
                for (i, v) in entry.values.enumerated() { other[i] += v }
            }
            result.append(TrendSeries(name: "Other", isOther: true, values: other))
        }
        return result
    }
}
