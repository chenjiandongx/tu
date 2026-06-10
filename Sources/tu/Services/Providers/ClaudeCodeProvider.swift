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
                    if let parsed = parseLineWithMeta(lineData, filePath: filePath) {
                        let (messageId, msg, outputTokens, hasStopReason) = parsed
                        if let existing = dedup[messageId] {
                            if (hasStopReason && !existing.hasStopReason) ||
                                (hasStopReason == existing.hasStopReason && outputTokens > existing.outputTokens) {
                                dedup[messageId] = (msg, outputTokens, hasStopReason)
                            }
                        } else {
                            dedup[messageId] = (msg, outputTokens, hasStopReason)
                        }
                    }
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty {
            if let parsed = parseLineWithMeta(buffer, filePath: filePath) {
                let (messageId, msg, outputTokens, hasStopReason) = parsed
                if let existing = dedup[messageId] {
                    if (hasStopReason && !existing.hasStopReason) ||
                        (hasStopReason == existing.hasStopReason && outputTokens > existing.outputTokens) {
                        dedup[messageId] = (msg, outputTokens, hasStopReason)
                    }
                } else {
                    dedup[messageId] = (msg, outputTokens, hasStopReason)
                }
            }
        }

        return dedup.values.filter(\.hasStopReason).map(\.msg)
    }

    private static func parseLineWithMeta(_ lineData: Data, filePath: String) -> (messageId: String, msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)? {
        guard lineData.count > 30 else { return nil }

        guard let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
              json["type"] as? String == "assistant",
              json["isSidechain"] as? Bool != true else {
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

        let timestamp = json["timestamp"]
        let date: String
        let hour: Int
        if let ts = timestamp as? String {
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let dt = fmt.date(from: ts) {
                (date, hour) = dateAndHour(from: dt)
            } else {
                fmt.formatOptions = [.withInternetDateTime]
                guard let dt = fmt.date(from: ts) else { return nil }
                (date, hour) = dateAndHour(from: dt)
            }
        } else if let ts = timestamp as? Double {
            let interval = ts > 1_000_000_000_000 ? ts / 1000 : ts
            let dt = Date(timeIntervalSince1970: interval)
            (date, hour) = dateAndHour(from: dt)
        } else {
            return nil
        }

        guard !date.isEmpty else { return nil }

        let sessionId = json["sessionId"] as? String ?? ""
        let cwd = json["cwd"] as? String ?? ""

        let msg = AssistantMessage(
            agent: .claudeCode,
            date: date,
            hour: hour,
            sessionId: sessionId,
            projectPath: cwd,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: messageId,
            filePath: filePath
        )
        return (messageId, msg, outputTokens, hasStopReason)
    }

    private static func dateAndHour(from date: Date) -> (date: String, hour: Int) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day, .hour], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day, let h = comps.hour else {
            return ("", 0)
        }
        return (String(format: "%04d-%02d-%02d", y, m, d), h)
    }
}
