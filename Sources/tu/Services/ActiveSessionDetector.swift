import Foundation

enum ActiveSessionDetector {
    static func isWorking(files: [(path: String, mtime: Int)], now: Int, threshold: Int = 10) -> Bool {
        files.contains { now - $0.mtime < threshold }
    }
}
