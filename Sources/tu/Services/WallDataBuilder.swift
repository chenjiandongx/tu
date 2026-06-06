import Foundation

struct WallDataBuilder {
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
        let allDates = enumerateDates(from: min(rangeFirst, firstDate), to: rangeLast)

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

        let activeDays = dailyUsage.values.filter { !$0.isEmpty }
        let summary = calculateSummary(activeDays: activeDays, allDays: classifiedDays, today: todayString())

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

    private func calculateSummary(activeDays: [DailyUsage], allDays: [WallDay], today: String) -> UsageSummary {
        let activeSet = Set(activeDays.map(\.date))
        return UsageSummary(
            activeDays: activeDays.count,
            totalTokens: activeDays.reduce(0) { $0 + $1.totalTokens },
            totalSessions: activeDays.reduce(0) { $0 + $1.sessionCount },
            longestStreak: longestStreak(activeSet: activeSet),
            currentStreak: currentStreak(activeSet: activeSet, today: today)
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

    private func enumerateDates(from start: String, to end: String) -> [String] {
        let cal = Calendar(identifier: .gregorian)

        // Align start to the Sunday on or before start
        let alignedStart: String
        if let startDate = parseDate(start) {
            let weekday = cal.component(.weekday, from: startDate) // 1=Sunday
            let daysBack = weekday - 1
            if daysBack > 0, let sunday = cal.date(byAdding: .day, value: -daysBack, to: startDate) {
                alignedStart = formatDateString(sunday)
            } else {
                alignedStart = start
            }
        } else {
            alignedStart = start
        }

        // Extend end to the Saturday of that week so every column is complete
        let alignedEnd: String
        if let endDate = parseDate(end) {
            let weekday = cal.component(.weekday, from: endDate) // 1=Sun ... 7=Sat
            let daysForward = 7 - weekday
            if daysForward > 0, let saturday = cal.date(byAdding: .day, value: daysForward, to: endDate) {
                alignedEnd = formatDateString(saturday)
            } else {
                alignedEnd = end
            }
        } else {
            alignedEnd = end
        }

        var dates: [String] = []
        var current = alignedStart
        while current <= alignedEnd {
            dates.append(current)
            guard let next = addDays(current, 1) else { break }
            current = next
        }
        return dates
    }

    private func parseDate(_ date: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: date)
    }

    private func formatDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    private func addDays(_ date: String, _ amount: Int) -> String? {
        let cal = Calendar(identifier: .gregorian)
        var comps = DateComponents()
        comps.year = Int(date.prefix(4))
        comps.month = Int(date.dropFirst(5).prefix(2))
        comps.day = Int(date.suffix(2))
        guard let d = cal.date(from: comps) else { return nil }
        guard let result = cal.date(byAdding: .day, value: amount, to: d) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: result)
    }

    private func daysBetween(_ start: String, _ end: String) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let s = formatter.date(from: start), let e = formatter.date(from: end) else { return 0 }
        return cal.dateComponents([.day], from: s, to: e).day ?? 0
    }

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
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }
}

private extension Array where Element: Comparable & Hashable {
    var unique: [Element] {
        Array(Set(self)).sorted()
    }
}
