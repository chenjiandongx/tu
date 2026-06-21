import OSLog

// Thin wrapper around OSSignposter so call sites stay one-line begin/end pairs.
// Signposts are no-ops at runtime when no tool (Instruments, Console, `log`)
// is capturing them, so leaving these in production has zero overhead.
enum Signposts {
    private static let signposter = OSSignposter(subsystem: "com.tu.app", category: "ColdStart")

    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }
}
