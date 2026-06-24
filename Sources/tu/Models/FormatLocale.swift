import Foundation

/// Pinned locale for stable date/number formatting regardless of user region.
/// Use for ISO-style strings, receipt text, and any format that must round-trip byte-identically.
enum FormatLocale {
    static let posix = Locale(identifier: "en_US_POSIX")
}
