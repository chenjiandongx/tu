import Foundation

// Shared by WallDataBuilderBuildTests and WallViewModelTests — both drive
// fixtures against yyyy-MM-dd string-keyed DailyUsage maps.
let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

func daysAgo(_ n: Int) -> String {
    let cal = Calendar(identifier: .gregorian)
    let d = cal.date(byAdding: .day, value: -n, to: Date.now)!
    return dateFormatter.string(from: d)
}

// MARK: - File helpers

// Shared by ProviderDedupTests, OpenCodeProviderTests, JSONLEnumerationTests.
func makeTempDir() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
