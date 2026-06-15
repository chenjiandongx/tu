import Foundation

enum ActiveSessionDetector {
    // Default 10 is a test convenience; all production call sites pass 15 explicitly
    // via AgentProvider.anyFileModifiedWithin — the 15s window absorbs mtime jitter.
    static func isWorking(files: [(path: String, mtime: Int)], now: Int, threshold: Int = 10) -> Bool {
        files.contains { now - $0.mtime < threshold }
    }
}
