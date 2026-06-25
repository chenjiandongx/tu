import Foundation
import Testing
@testable import tu

@Test func testFileMtimeReturnsZeroForMissingFile() throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("tu-mtime-missing-\(UUID().uuidString)")
    // Sanity: confirm the file really doesn't exist.
    #expect(!FileManager.default.fileExists(atPath: url.path))
    #expect(url.fileMtime == 0)
}

@Test func testFileMtimeReturnsPositiveSecondsForExistingFile() throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("tu-mtime-live-\(UUID().uuidString)")
    try Data().write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let mtime = url.fileMtime
    #expect(mtime > 0)
    // Within a few seconds of now — generous bound to keep the test stable on slow CI.
    let now = Int(Date.now.timeIntervalSince1970)
    #expect(mtime <= now)
    #expect(mtime >= now - 60)
}

@Test func testFileMtimeMatchesFileManagerAttribute() throws {
    // Cross-check the extension against FileManager.attributesOfItem so the
    // extension stays consistent with the canonical mtime source.
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("tu-mtime-crosscheck-\(UUID().uuidString)")
    try Data().write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    let expected = Int((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
    #expect(url.fileMtime == expected)
}
