import Foundation

enum TimestampFormatters {
    // ISO8601DateFormatter is not Sendable and not documented as thread-safe, so each
    // access returns a fresh instance. Provider parseFile runs in concurrent task groups,
    // and per-call instantiation matches the pre-extraction cost (two inits per file).
    static var full: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
    static var basic: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }
}

func dateAndHour(from date: Date) -> (date: String, hour: Int) {
    let cal = Calendar.current
    let comps = cal.dateComponents([.year, .month, .day, .hour], from: date)
    guard let y = comps.year, let m = comps.month, let d = comps.day, let h = comps.hour else {
        return ("", 0)
    }
    return (String(format: "%04d-%02d-%02d", y, m, d), h)
}

func parseTimestamp(
    _ value: Any?,
    formatterFull: ISO8601DateFormatter,
    formatterBasic: ISO8601DateFormatter
) -> (date: String, hour: Int, timestamp: Double)? {
    guard let value else { return nil }
    if let ts = value as? String {
        if let dt = formatterFull.date(from: ts) {
            let dh = dateAndHour(from: dt)
            return (dh.date, dh.hour, dt.timeIntervalSince1970)
        }
        if let dt = formatterBasic.date(from: ts) {
            let dh = dateAndHour(from: dt)
            return (dh.date, dh.hour, dt.timeIntervalSince1970)
        }
        return nil
    } else if let ts = value as? Double {
        // Epoch heuristic: > 1e12 must be milliseconds (1e12 seconds ≈ year 33658).
        // Int branch below uses 999_999_999_999 — same boundary, Int can't hold 1e12.
        let interval = ts > 1_000_000_000_000 ? ts / 1000 : ts
        let dh = dateAndHour(from: Date(timeIntervalSince1970: interval))
        return (dh.date, dh.hour, interval)
    } else if let ts = value as? Int {
        let interval = ts > 999_999_999_999 ? Double(ts) / 1000 : Double(ts)
        let dh = dateAndHour(from: Date(timeIntervalSince1970: interval))
        return (dh.date, dh.hour, interval)
    }
    return nil
}

// Stable string form of a raw JSON timestamp for provider dedup keys: Codex
// emits ISO strings, Kimi epoch-ms numbers. String first so numeric-looking
// ISO strings stay verbatim.
func stringifyTimestamp(_ value: Any?) -> String {
    if let ts = value as? String { return ts }
    if let ts = value as? Double { return String(ts) }
    if let ts = value as? Int { return String(ts) }
    return ""
}
