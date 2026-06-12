import Foundation

enum DurationFormatter {
    static func format(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0s" }
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let wholeHours = seconds / 3600
        let remainderMinutes = (seconds % 3600) / 60
        if remainderMinutes == 0 {
            return "\(wholeHours)h"
        }
        return "\(wholeHours)h \(remainderMinutes)m"
    }
}
