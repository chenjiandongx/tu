import Foundation

// Resolves `~/Library/Application Support/tu/<filename>`. The fallback matters:
// `NSHomeDirectory()` alone drops `Library/Application Support` and would write
// to `~/`, but in practice `applicationSupportDirectory` is always present.
func appSupportFile(_ filename: String) -> URL {
    if let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
        return base.appendingPathComponent("tu", isDirectory: true)
            .appendingPathComponent(filename)
    }
    return FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/tu", isDirectory: true)
        .appendingPathComponent(filename)
}
