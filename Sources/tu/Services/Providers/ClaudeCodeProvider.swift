import Foundation

// JSONSerialization + [String: Any] parsing is deliberate, not a smell.
// Codable was benchmarked and rejected — per-key decode overhead doesn't
// fit the budget for these high-volume JSONL parsers. Do not refactor.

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

        return projectDirs
            .filter(\.hasDirectoryPath)
            .flatMap { JSONLEnumeration.collect(in: $0) }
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
        return ParentModelResolver.apply(to: results)
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        // Claude emits multiple ai-title rows per session as the title is rewritten;
        // each session lives in its own JSONL so cross-file dedup is unnecessary,
        // but we keep the accumulator to tolerate any stray cross-file collisions.
        var latest: [String: SessionMeta] = [:]
        await withTaskGroup(of: [SessionMeta].self) { group in
            for file in files {
                let path = file.path
                let mtime = TimeInterval(file.mtime)
                group.addTask { SessionTitleScanner.scan(URL(fileURLWithPath: path), fileMtime: mtime) }
            }
            for await partial in group {
                for meta in partial {
                    upsertLatestMeta(meta, into: &latest)
                }
            }
        }
        return Array(latest.values)
    }

    // Claude's JSONL carries both assistant messages and ai-title rows in the
    // same file; merging the extractors halves the cold-start I/O + decode cost.
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        guard metadataFiles.isEmpty else {
            let messages = try await parseFiles(messageFiles)
            let meta = try await parseSessionMeta(messageFiles + metadataFiles)
            return (messages, meta)
        }

        struct FileResult {
            let messages: [AssistantMessage]
            let meta: [SessionMeta]
        }

        var messages: [AssistantMessage] = []
        var latest: [String: SessionMeta] = [:]
        await withTaskGroup(of: FileResult.self) { group in
            for file in messageFiles {
                let path = file.path
                let mtime = TimeInterval(file.mtime)
                group.addTask {
                    if let result = try? FileParser.parseFileAndMeta(URL(fileURLWithPath: path), fileMtime: mtime) {
                        return FileResult(messages: result.messages, meta: result.meta)
                    }
                    return FileResult(messages: [], meta: [])
                }
            }
            for await result in group {
                messages.append(contentsOf: result.messages)
                for meta in result.meta {
                    upsertLatestMeta(meta, into: &latest)
                }
            }
        }
        return (ParentModelResolver.apply(to: messages), Array(latest.values))
    }
}

private struct ParentModelResolver {
    private var timelines: [String: [(timestamp: Double, model: String)]] = [:]

    static func apply(to messages: [AssistantMessage]) -> [AssistantMessage] {
        var resolver = ParentModelResolver()
        return messages.map { resolver.resolve($0) }
    }

    private mutating func resolve(_ message: AssistantMessage) -> AssistantMessage {
        guard !Self.isKnownModel(message.model) else { return message }

        let fileURL = URL(fileURLWithPath: message.filePath)
        let subagentDir = fileURL.deletingLastPathComponent()
        guard subagentDir.lastPathComponent == "subagents" else { return message }

        // Incremental scans can contain only the subagent file, so the parent
        // timeline must be readable on demand rather than depend on the batch.
        let sessionDir = subagentDir.deletingLastPathComponent()
        let parentURL = sessionDir.deletingLastPathComponent()
            .appendingPathComponent("\(sessionDir.lastPathComponent).jsonl")
        let cacheKey = parentURL.path
        if timelines[cacheKey] == nil {
            timelines[cacheKey] = Self.loadTimeline(parentURL)
        }
        guard let timeline = timelines[cacheKey],
              let model = Self.model(at: message.timestamp, in: timeline) else { return message }

        return AssistantMessage(
            agent: message.agent,
            date: message.date,
            hour: message.hour,
            sessionId: message.sessionId,
            projectPath: message.projectPath,
            model: model,
            inputTokens: message.inputTokens,
            outputTokens: message.outputTokens,
            cacheCreationTokens: message.cacheCreationTokens,
            cacheReadTokens: message.cacheReadTokens,
            dedupKey: message.dedupKey,
            filePath: message.filePath,
            timestamp: message.timestamp
        )
    }

    private static func isKnownModel(_ model: String) -> Bool {
        let value = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !value.isEmpty && value != "unknown" && value != "<synthetic>"
    }

    private static func loadTimeline(_ fileURL: URL) -> [(timestamp: Double, model: String)] {
        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic
        var timeline: [(timestamp: Double, model: String)] = []

        JSONLEnumeration.forEachLine(in: fileURL) { lineData in
            guard lineData.count > 30,
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  json["type"] as? String == "assistant",
                  json["isSidechain"] as? Bool != true,
                  let message = json["message"] as? [String: Any],
                  let model = message["model"] as? String,
                  isKnownModel(model),
                  let parsed = parseTimestamp(json["timestamp"], formatterFull: fmtFull, formatterBasic: fmtBasic)
            else { return true }
            timeline.append((parsed.timestamp, model))
            return true
        }
        return timeline.sorted { $0.timestamp < $1.timestamp }
    }

    private static func model(
        at timestamp: Double,
        in timeline: [(timestamp: Double, model: String)]
    ) -> String? {
        timeline.last(where: { $0.timestamp <= timestamp })?.model ?? timeline.first?.model
    }
}

private enum SessionTitleScanner {
    // ai-title rows carry no timestamp; the file mtime is the closest proxy for
    // "when this title was captured". Within a file, last-line-wins (Claude
    // rewrites titles over time so the final row is the most recent).
    static func scan(_ fileURL: URL, fileMtime: TimeInterval) -> [SessionMeta] {
        var lastPerSession = [String: SessionMeta]()
        JSONLEnumeration.forEachLine(in: fileURL) { lineData in
            guard lineData.count > 30,
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let parsed = parseTitle(json: json, fileMtime: fileMtime) else {
                return true
            }
            lastPerSession[parsed.sessionId] = parsed
            return true
        }
        return Array(lastPerSession.values)
    }

    static func parseTitle(json: [String: Any], fileMtime: TimeInterval) -> SessionMeta? {
        guard json["type"] as? String == "ai-title" else { return nil }

        guard let title = json["aiTitle"] as? String,
              !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        guard let sessionId = json["sessionId"] as? String, !sessionId.isEmpty else { return nil }

        return SessionMeta(sessionId: sessionId, agent: .claudeCode, title: title, capturedAt: fileMtime)
    }
}

private enum FileParser {

    static func parseFile(_ fileURL: URL) throws -> [AssistantMessage] {
        let (messages, _) = try parseFileAndMeta(fileURL, fileMtime: 0)
        return messages
    }

    static func parseFileAndMeta(_ fileURL: URL, fileMtime: TimeInterval) throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        let filePath = fileURL.path

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var dedup: [String: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)] = [:]
        var lastPerSession = [String: SessionMeta]()

        JSONLEnumeration.forEachLine(in: fileURL) { lineData in
            guard lineData.count > 30,
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                return true
            }
            if let parsed = parseMessage(
                json: json, filePath: filePath, fmtFull: fmtFull, fmtBasic: fmtBasic
            ) {
                upsertDedup(parsed, into: &dedup)
            }
            if let title = SessionTitleScanner.parseTitle(json: json, fileMtime: fileMtime) {
                lastPerSession[title.sessionId] = title
            }
            return true
        }

        // Only emit messages with stop_reason: partial/duplicate stream fragments lack it.
        let messages = dedup.values.filter(\.hasStopReason).map(\.msg)
        return (messages, Array(lastPerSession.values))
    }

    private static func upsertDedup(
        _ parsed: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool),
        into dedup: inout [String: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)]
    ) {
        let key = parsed.msg.dedupKey
        if let existing = dedup[key] {
            // Prefer the entry with stop_reason; when both have it, prefer more output tokens (completeness proxy).
            if (parsed.hasStopReason && !existing.hasStopReason) ||
                (parsed.hasStopReason == existing.hasStopReason && parsed.outputTokens > existing.outputTokens) {
                dedup[key] = parsed
            }
        } else {
            dedup[key] = parsed
        }
    }

    private static func parseMessage(
        json: [String: Any], filePath: String,
        fmtFull: ISO8601DateFormatter, fmtBasic: ISO8601DateFormatter
    ) -> (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)? {
        guard json["type"] as? String == "assistant" else {
            return nil
        }

        let message = json["message"] as? [String: Any]
        let messageId = message?["id"] as? String ?? ""
        guard !messageId.isEmpty else { return nil }

        let hasStopReason = message?["stop_reason"] != nil
        let usage = message?["usage"] as? [String: Any]
        let model = message?["model"] as? String ?? "unknown"

        // Claude Code emits this sentinel for tool/agent scaffolding; not a real pricing target.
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
