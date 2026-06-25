import Foundation

/// Picker options for date-range slicing. `.custom` carries user-picked bounds; presets are stored separately.
enum TimeRange: Equatable, Hashable, Sendable {
    case today
    case lastSevenDays
    case lastThirtyDays
    case allTime
    case custom(start: Date, end: Date)

    static var presets: [TimeRange] {
        [.today, .lastSevenDays, .lastThirtyDays, .allTime]
    }

    /// Default bounds for the Custom… popover when no custom range is active.
    /// Mirrors `.lastThirtyDays` so the picker's first open feels consistent.
    static var defaultCustomRange: (start: Date, end: Date) {
        let end = calendar.startOfDay(for: Date.now)
        let start = calendar.date(byAdding: .day, value: -29, to: end) ?? end
        return (start, end)
    }

    var displayName: String {
        switch self {
        case .today: "Today"
        case .lastSevenDays: "Last 7 days"
        case .lastThirtyDays: "Last 30 days"
        case .allTime: "All time"
        case .custom(let start, let end): "\(Self.shortFormatter.string(from: start)) – \(Self.shortFormatter.string(from: end))"
        }
    }

    /// `yyyy-MM-dd` bounds for SQL predicates, inclusive on both ends.
    /// `nil` for `.allTime` (no date filter).
    func dateBounds() -> (start: String, end: String)? {
        switch self {
        case .allTime:
            return nil
        case .today:
            let s = Self.calendar.startOfDay(for: Date.now)
            let str = Self.boundsFormatter.string(from: s)
            return (str, str)
        case .lastSevenDays:
            return Self.relativeBounds(daysBack: 6)
        case .lastThirtyDays:
            return Self.relativeBounds(daysBack: 29)
        case .custom(let start, let end):
            let s = Self.calendar.startOfDay(for: start)
            let e = Self.calendar.startOfDay(for: end)
            return (Self.boundsFormatter.string(from: s), Self.boundsFormatter.string(from: e))
        }
    }

    private static let boundsFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = FormatLocale.posix
        return f
    }()

    private static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        f.locale = FormatLocale.posix
        return f
    }()

    private static let calendar = Calendar(identifier: .gregorian)

    private static func relativeBounds(daysBack: Int) -> (start: String, end: String) {
        let now = Date.now
        let end = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -daysBack, to: end) ?? end
        return (boundsFormatter.string(from: start), boundsFormatter.string(from: end))
    }
}

/// Index of the trailing "Custom…" menu item in TimeRangePicker.
let timeRangeCustomItemIndex = TimeRange.presets.count + 1
