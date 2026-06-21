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
        return results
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
                    if let existing = latest[meta.sessionId], existing.capturedAt >= meta.capturedAt {
                        continue
                    }
                    latest[meta.sessionId] = meta
                }
            }
        }
        return Array(latest.values)
    }

    // Merged single-pass variant: each JSONL file holds both assistant messages
    // and ai-title rows, so reading it once and dispatching each line to both
    // extractors halves I/O + JSON decode cost on cold start.
    // metadataFiles is always empty for Claude (no enumerateSessionMetaFiles
    // override); the defensive guard keeps behavior correct if that ever changes.
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        guard metadataFiles.isEmpty else {
            return try await parseFilesAndMetaFallback(messageFiles: messageFiles, metadataFiles: metadataFiles)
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
                    if let existing = latest[meta.sessionId], existing.capturedAt >= meta.capturedAt {
                        continue
                    }
                    latest[meta.sessionId] = meta
                }
            }
        }
        return (messages, Array(latest.values))
    }

    private func parseFilesAndMetaFallback(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        let messages = try await parseFiles(messageFiles)
        let meta = try await parseSessionMeta(messageFiles + metadataFiles)
        return (messages, meta)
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

    // Shared extractor: takes a pre-decoded JSON dict so the merged walker in
    // FileParser.parseFileAndMeta can decode each line once and dispatch to
    // both parseMessage and parseTitle.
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

    // Single-pass walker: reads the file in 64 KiB chunks, decodes each JSONL
    // line once, and dispatches to parseMessage (assistant rows) and
    // SessionTitleScanner.parseTitle (ai-title rows). Halves I/O + JSON decode
    // cost vs running parseFiles + parseSessionMeta separately.
    static func parseFileAndMeta(_ fileURL: URL, fileMtime: TimeInterval) throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let filePath = fileURL.path

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var dedup: [String: (msg: AssistantMessage, outputTokens: Int, hasStopReason: Bool)] = [:]
        var lastPerSession = [String: SessionMeta]()
        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while true {
            let chunk = handle.readData(ofLength: FileParserConstants.readChunkSize)
            if chunk.isEmpty && buffer.isEmpty { break }
            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: newline) {
                let lineData = buffer[..<newlineIndex]
                buffer = buffer[(newlineIndex + 1)...]
                guard !lineData.isEmpty,
                      lineData.count > 30,
                      let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                    continue
                }
                if let parsed = parseMessage(
                    json: json, filePath: filePath, fmtFull: fmtFull, fmtBasic: fmtBasic
                ) {
                    upsertDedup(parsed, into: &dedup)
                }
                if let title = SessionTitleScanner.parseTitle(json: json, fileMtime: fileMtime) {
                    lastPerSession[title.sessionId] = title
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty,
           buffer.count > 30,
           let json = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
            if let parsed = parseMessage(
                json: json, filePath: filePath, fmtFull: fmtFull, fmtBasic: fmtBasic
            ) {
                upsertDedup(parsed, into: &dedup)
            }
            if let title = SessionTitleScanner.parseTitle(json: json, fileMtime: fileMtime) {
                lastPerSession[title.sessionId] = title
            }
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

    // Shared extractor: takes pre-decoded JSON so parseFileAndMeta can decode
    // once and dispatch to both parseMessage and parseTitle.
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
