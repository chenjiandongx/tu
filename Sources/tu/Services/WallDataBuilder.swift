import Foundation

enum WallWindow {
    static let heatmapWeekCount = 26  // matches GitHub's default contribution-graph width (≈6 months)
}

struct WallDataBuilder {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
    private static let calendar = Calendar(identifier: .gregorian)

    /// Rolling `weekCount`-week window of full Sunday→Saturday columns. The rightmost
    /// column is the current week; future days past today render as empty cells.
    static func weekWindow(weekCount: Int) -> (first: String, last: String) {
        let today = Date.now
        let weekday = calendar.component(.weekday, from: today) // 1=Sunday
        let daysBackToSunday = weekday - 1
        // Safe: all three dates derive from Date.now with a gregorian calendar;
        // date(byAdding:) is unreachable-nil in practice for these inputs.
        let thisSunday = calendar.date(byAdding: .day, value: -daysBackToSunday, to: today)!
        let windowStart = calendar.date(byAdding: .weekOfYear, value: -(weekCount - 1), to: thisSunday)!
        let windowEnd = calendar.date(byAdding: .day, value: 6, to: thisSunday)!
        return (formatter.string(from: windowStart), formatter.string(from: windowEnd))
    }

    func build(dailyUsage: [String: DailyUsage], metric: Metric, dateRange: (first: String, last: String)? = nil) -> WallData {
        guard !dailyUsage.isEmpty else {
            return WallData(days: [], metric: metric, summary: .empty, projects: [], models: [])
        }

        let dates = dailyUsage.keys.sorted()
        guard let firstDate = dates.first, let lastDate = dates.last else {
            return WallData(days: [], metric: metric, summary: .empty, projects: [], models: [])
        }

        let rangeFirst = dateRange?.first ?? firstDate
        let rangeLast = max(dateRange?.last ?? lastDate, lastDate, todayString())
        let allDates = enumerateDates(from: rangeFirst, to: rangeLast)

        let days = allDates.map { date -> WallDay in
            let usage = dailyUsage[date] ?? .empty(date: date)
            return WallDay(
                id: date,
                date: date,
                value: metric.value(for: usage),
                level: 0,
                usage: usage
            )
        }

        let values = days.map(\.value)
        let levels = classifyMetricValues(values)

        let classifiedDays = days.enumerated().map { index, day in
            WallDay(
                id: day.id,
                date: day.date,
                value: day.value,
                level: levels[index],
                usage: day.usage
            )
        }

        let allActiveDays = dailyUsage.values.filter { !$0.isEmpty }
        let allTimeActiveSet = Set(allActiveDays.map(\.date))
        // Summary window is fixed at the rolling 30d — couples the builder to
        // TimeRange.lastThirtyDays, which is intentional: every call site wants
        // the same window and exposing it as a param only created tuple-label
        // drift vs the heatmap's dateRange.
        // lastThirtyDays cannot return nil; the empty-return branch is unreachable
        // but documents the assumption and removes the crash path.
        guard let summaryBounds = TimeRange.lastThirtyDays.dateBounds() else {
            return WallData(days: [], metric: metric, summary: .empty, projects: [], models: [])
        }
        let summaryActiveDays = allActiveDays.filter { $0.date >= summaryBounds.start && $0.date <= summaryBounds.end }
        let summary = calculateSummary(summaryActiveDays: summaryActiveDays, allTimeActiveSet: allTimeActiveSet, today: todayString())

        let allProjects = dailyUsage.values.flatMap { $0.projects }.sorted().unique
        let allModels = dailyUsage.values.flatMap { $0.models }.sorted().unique

        return WallData(
            days: classifiedDays,
            metric: metric,
            summary: summary,
            projects: allProjects,
            models: allModels
        )
    }

    func classifyMetricValues(_ values: [Int]) -> [Int] {
        let nonZero = values.filter { $0 > 0 }.sorted()
        if nonZero.isEmpty { return values.map { _ in 0 } }
        // Single active day: quartiles collapse to zero; force level 4 so the lone cell
        // stands out instead of disappearing into the "no activity" bucket.
        if nonZero.count == 1 { return values.map { $0 > 0 ? 4 : 0 } }

        let q1 = quantile(nonZero, 0.25)
        let q2 = quantile(nonZero, 0.50)
        let q3 = quantile(nonZero, 0.75)

        return values.map { v in
            if v <= 0 { return 0 }
            if v <= q1 { return 1 }
            if v <= q2 { return 2 }
            if v <= q3 { return 3 }
            return 4
        }
    }

    private func calculateSummary(summaryActiveDays: [DailyUsage], allTimeActiveSet: Set<String>, today: String) -> UsageSummary {
        return UsageSummary(
            totalTokens: summaryActiveDays.reduce(0) { $0 + $1.totalTokens },
            totalRequests: summaryActiveDays.reduce(0) { $0 + $1.requestCount },
            totalActiveHours: summaryActiveDays.reduce(0) { $0 + $1.activeHours },
            totalCostUSD: summaryActiveDays.reduce(0) { $0 + $1.costUSD },
            longestStreak: longestStreak(activeSet: allTimeActiveSet),
            currentStreak: currentStreak(activeSet: allTimeActiveSet, today: today)
        )
    }

    private func longestStreak(activeSet: Set<String>) -> Int {
        guard !activeSet.isEmpty else { return 0 }
        let sorted = activeSet.sorted()
        var longest = 0
        var current = 0
        var previous: String?

        for date in sorted {
            if let prev = previous, daysBetween(prev, date) == 1 {
                current += 1
            } else {
                current = 1
            }
            longest = max(longest, current)
            previous = date
        }

        return longest
    }

    private func currentStreak(activeSet: Set<String>, today: String) -> Int {
        var streak = 0
        var current = today

        while activeSet.contains(current) {
            streak += 1
            guard let next = addDays(current, -1) else { break }
            current = next
        }

        return streak
    }

    func enumerateDates(from start: String, to end: String) -> [String] {
        guard let startDate = parseDate(start), let endDate = parseDate(end) else { return [] }

        // Align start to the Sunday on or before start (1=Sunday)
        let weekday = Self.calendar.component(.weekday, from: startDate)
        let alignedStart = Self.calendar.date(byAdding: .day, value: -(weekday - 1), to: startDate) ?? startDate

        var dates: [String] = []
        var current = alignedStart
        while current <= endDate {
            dates.append(formatDateString(current))
            guard let next = Self.calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return dates
    }

    private func parseDate(_ date: String) -> Date? {
        Self.formatter.date(from: date)
    }

    private func formatDateString(_ date: Date) -> String {
        Self.formatter.string(from: date)
    }

    private func addDays(_ date: String, _ amount: Int) -> String? {
        var comps = DateComponents()
        comps.year = Int(date.prefix(4))
        comps.month = Int(date.dropFirst(5).prefix(2))
        comps.day = Int(date.suffix(2))
        guard let d = Self.calendar.date(from: comps) else { return nil }
        guard let result = Self.calendar.date(byAdding: .day, value: amount, to: d) else { return nil }
        return Self.formatter.string(from: result)
    }

    private func daysBetween(_ start: String, _ end: String) -> Int {
        guard let s = parseDate(start), let e = parseDate(end) else { return 0 }
        return Self.calendar.dateComponents([.day], from: s, to: e).day ?? 0
    }

    // R-7 quantile convention: linear interpolation between sorted[floor] and sorted[floor+1]. Don't "fix" to nearest-rank without re-checking quartile bucketing.
    private func quantile(_ sorted: [Int], _ q: Double) -> Int {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let pos = Double(sorted.count - 1) * q
        let base = Int(floor(pos))
        let rest = pos - Double(base)
        let current = sorted[base]
        let next = sorted.count > base + 1 ? sorted[base + 1] : current
        return Int(Double(current) + rest * Double(next - current))
    }

    private func todayString() -> String {
        Self.formatter.string(from: Date.now)
    }
}

private extension Array where Element: Comparable & Hashable {
    var unique: [Element] {
        Array(Set(self)).sorted()
    }
}
