import Foundation

extension URL {
    // mtime in unix seconds; 0 when the file is missing or the attribute is
    // unavailable. Used by providers that need a single file's mtime (Codex
    // session index, OpenCode db) without standing up a DirectoryEnumerator.
    var fileMtime: Int {
        Int((try? resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }
}
