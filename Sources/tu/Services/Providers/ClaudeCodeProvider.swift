import Foundation

struct ClaudeCodeProvider: AgentProvider {
    let agent: Agent = .claudeCode

    private let projectsBaseURL: URL

    init(projectsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")) {
        self.projectsBaseURL = projectsBaseURL
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: projectsBaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let projectDirs = try? fm.contentsOfDirectory(at: projectsBaseURL, includingPropertiesForKeys: nil) else { return [] }

        var allFiles: [(path: String, mtime: Int)] = []
        for dir in projectDirs where dir.hasDirectoryPath {
            guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                let mtime = Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
                allFiles.append((path: url.path, mtime: mtime))
            }
        }
        return allFiles
    }

    func anyFileModifiedWithin(threshold: Int, now: Int) -> Bool {
        let fm = FileManager.default
        guard let projectDirs = try? fm.contentsOfDirectory(at: projectsBaseURL, includingPropertiesForKeys: nil) else { return false }

        for dir in projectDirs where dir.hasDirectoryPath {
            guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                let mtime = Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
                if now - mtime < threshold { return true }
            }
        }
        return false
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var results: [AssistantMessage] = []
        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                group.addTask {
                    (try? FileParser.parseFile(URL(fileURLWithPath: file.path))) ?? []
                }
            }
            for await messages in group {
                results.append(contentsOf: messages)
            }
        }
        return results
    }
}

// Stateless file parser — safe to call from any task
private enum FileParser {

    static func parseFile(_ fileURL: URL) throws -> [AssistantMessage] {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let filePath = fileURL.path

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var dedup: [String: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)] = [:]
        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while true {
            let chunk = handle.readData(ofLength: 64 * 1024)
            if chunk.isEmpty && buffer.isEmpty { break }
            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: newline) {
                let lineData = buffer[..<newlineIndex]
                buffer = buffer[(newlineIndex + 1)...]
                if !lineData.isEmpty {
                    if let parsed = parseLineWithMeta(lineData, filePath: filePath, fmtFull: fmtFull, fmtBasic: fmtBasic) {
                        upsertDedup(parsed, into: &dedup)
                    }
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty {
            if let parsed = parseLineWithMeta(buffer, filePath: filePath, fmtFull: fmtFull, fmtBasic: fmtBasic) {
                upsertDedup(parsed, into: &dedup)
            }
        }

        return dedup.values.filter(\.hasStopReason).map(\.msg)
    }

    private static func upsertDedup(
        _ parsed: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool),
        into dedup: inout [String: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)]
    ) {
        let key = parsed.msg.dedupKey
        if let existing = dedup[key] {
            if (parsed.hasStopReason && !existing.hasStopReason) ||
                (parsed.hasStopReason == existing.hasStopReason && parsed.outputTokens > existing.outputTokens) {
                dedup[key] = parsed
            }
        } else {
            dedup[key] = parsed
        }
    }

    private static func parseLineWithMeta(
        _ lineData: Data, filePath: String,
        fmtFull: ISO8601DateFormatter, fmtBasic: ISO8601DateFormatter
    ) -> (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)? {
        guard lineData.count > 30 else { return nil }

        guard let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
              json["type"] as? String == "assistant" else {
            return nil
        }

        let message = json["message"] as? [String: Any]
        let messageId = message?["id"] as? String ?? ""
        guard !messageId.isEmpty else { return nil }

        let hasStopReason = message?["stop_reason"] != nil
        let usage = message?["usage"] as? [String: Any]
        let model = message?["model"] as? String ?? "unknown"

        if model == "<synthetic>" { return nil }

        let inputTokens = usage?["input_tokens"] as? Int ?? 0
        let outputTokens = usage?["output_tokens"] as? Int ?? 0
        let cacheCreation = usage?["cache_creation_input_tokens"] as? Int ?? 0
        let cacheRead = usage?["cache_read_input_tokens"] as? Int ?? 0

        guard inputTokens > 0 || outputTokens > 0 else { return nil }

        guard let parsed = parseTimestamp(json["timestamp"], formatterFull: fmtFull, formatterBasic: fmtBasic),
              !parsed.date.isEmpty else {
            return nil
        }

        let sessionId = json["sessionId"] as? String ?? ""
        let cwd = json["cwd"] as? String ?? ""

        let msg = AssistantMessage(
            agent: .claudeCode,
            date: parsed.date,
            hour: parsed.hour,
            sessionId: sessionId,
            projectPath: cwd,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: messageId,
            filePath: filePath,
            timestamp: parsed.timestamp
        )
        return (msg, outputTokens, hasStopReason)
    }
}
