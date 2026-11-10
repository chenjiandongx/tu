import Foundation

enum JSONLEnumeration {
    static func collect(in dir: URL) -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }

        var allFiles: [(path: String, mtime: Int)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            allFiles.append((path: url.path, mtime: url.fileMtime))
        }
        return allFiles
    }

    // Streams non-empty JSONL lines from `url` into `parse`. Returns silently
    // when the file can't be opened — callers treat missing files as empty.
    // `parse` returns false to stop enumeration early (used by scanners that
    // only need the first matching row, e.g. CodexReviewModelResolver).
    //
    // Whole-file read avoids the O(N²) copy-on-write that a chunked-read +
    // slice-and-reassign loop triggers: slicing makes the buffer share storage
    // with its prior incarnation, and the next append detaches via a full copy.
    static func forEachLine(in url: URL, _ parse: (Data) -> Bool) {
        guard let data = try? Data(contentsOf: url) else { return }
        forEachLine(in: data, parse)
    }

    // In-memory variant for callers that already hold the decoded bytes
    // (e.g. a decompressed zstd session log).
    static func forEachLine(in data: Data, _ parse: (Data) -> Bool) {
        let newline = UInt8(ascii: "\n")
        var start = data.startIndex
        let end = data.endIndex
        while start < end {
            guard let idx = data[start..<end].firstIndex(of: newline) else {
                _ = parse(data[start..<end])
                return
            }
            if idx > start, !parse(data[start..<idx]) { return }
            start = data.index(after: idx)
        }
    }
}
