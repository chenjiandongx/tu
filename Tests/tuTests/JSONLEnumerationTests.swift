import Foundation
import Testing
@testable import tu

// JSONLEnumeration.collect(in:) is a 16-LOC pure file-enumerator wrapper
// only exercised indirectly via Codex archived-sessions enumeration. These
// tests pin the .jsonl filter and the missing-dir / mtime-fallback paths.

private func makeTempDir() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func testCollectReturnsOnlyJSONLFiles() throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    for name in ["a.jsonl", "b.txt", "c.jsonl", "d.log", ".hidden.jsonl"] {
        try "content".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    let result = JSONLEnumeration.collect(in: dir)
    let names = Set(result.map { URL(fileURLWithPath: $0.path).lastPathComponent })

    // Includes .hidden.jsonl — the filter is on extension only, not visibility.
    #expect(names == ["a.jsonl", "c.jsonl", ".hidden.jsonl"])
    #expect(result.allSatisfy { $0.path.hasSuffix(".jsonl") })
}

@Test func testCollectReturnsEmptyForMissingDir() {
    let nonexistent = FileManager.default.temporaryDirectory
        .appendingPathComponent("does-not-exist-\(UUID().uuidString)")

    // FileManager.enumerator returns nil for a missing path; collect maps that to [].
    let result = JSONLEnumeration.collect(in: nonexistent)
    #expect(result.isEmpty)
}

@Test func testCollectReturnsPopulatedMtime() throws {
    // Synthesizing a file without contentModificationDate is impractical on
    // macOS — the key is always populated for real files. Instead, pin the
    // positive path: a freshly written file's mtime should be ~now.
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let before = Date().timeIntervalSince1970
    try "content".write(to: dir.appendingPathComponent("fresh.jsonl"),
                        atomically: true, encoding: .utf8)
    let after = Date().timeIntervalSince1970

    let result = JSONLEnumeration.collect(in: dir)
    #expect(result.count == 1)
    let mtime = result[0].mtime
    // mtime is rounded to Int seconds; allow 1s slack on either side.
    #expect(mtime >= Int(before) - 1)
    #expect(mtime <= Int(after) + 1)
}
