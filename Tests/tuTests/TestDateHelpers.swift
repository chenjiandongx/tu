import Foundation
@testable import tu

// Shared by WallDataBuilderBuildTests and WallViewModelTests — both drive
// fixtures against yyyy-MM-dd string-keyed DailyUsage maps.
let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = FormatLocale.posix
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

// Shared by ProviderSessionMetaTests, ProviderDedupTests, CodexReviewModelResolverTests.
func writeFile(_ dir: URL, name: String, content: String) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}
