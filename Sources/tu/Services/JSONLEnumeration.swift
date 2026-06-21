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

    // Streams non-empty JSONL lines from `url` into `parse`. Chunk-reads at
    // FileParserConstants.readChunkSize, splits on newline, handles a possible
    // trailing line without a newline. `parse` returns false to stop enumeration
    // early (e.g. once enough metadata has been collected). Returns silently
    // when the file can't be opened — callers treat missing files as empty results.
    static func forEachLine(in url: URL, _ parse: (Data) -> Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }

        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while true {
            let chunk = handle.readData(ofLength: FileParserConstants.readChunkSize)
            if chunk.isEmpty && buffer.isEmpty { break }
            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: newline) {
                let lineData = buffer[..<newlineIndex]
                buffer = buffer[(newlineIndex + 1)...]
                if !lineData.isEmpty, !parse(lineData) { return }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty, !parse(buffer) { return }
    }
}
