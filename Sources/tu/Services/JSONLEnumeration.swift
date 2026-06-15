import Foundation

enum JSONLEnumeration {
    // Walks a directory tree recursively and returns (path, mtime) for every
    // .jsonl file. Missing/unreadable dir returns []. Shared by providers that
    // store transcripts as JSONL (Claude Code, Codex).
    static func collect(in dir: URL) -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }

        var allFiles: [(path: String, mtime: Int)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let mtime = Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
            allFiles.append((path: url.path, mtime: mtime))
        }
        return allFiles
    }
}
