import Foundation

enum ActivityDetection {
    // 30s window absorbs mtime jitter — files modified within the last 30s
    // are treated as "agent is actively writing".
    static let windowSeconds: Int = 30
}

enum ActiveSessionDetector {
    static func isWorking(files: [(path: String, mtime: Int)], now: Int, threshold: Int = ActivityDetection.windowSeconds) -> Bool {
        files.contains { now - $0.mtime < threshold }
    }
}
