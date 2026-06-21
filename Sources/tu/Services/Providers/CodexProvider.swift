import Foundation

struct CodexProvider: AgentProvider {
    let agent: Agent = .codex

    private let sessionsBaseURL: URL
    // Hardcoded independently of sessionsBaseURL to mirror upstream's independent
    // SESSIONS_SUBDIR / ARCHIVED_SESSIONS_SUBDIR constants in codex-rs/core/src/rollout/mod.rs.
    private let archivedSessionsBaseURL: URL
    // Newer Codex (>= 0.127) maintains ~/.codex/session_index.jsonl as the
    // authoritative title index; rollout-internal thread_name_updated events
    // were dropped from new versions. sessionsBaseURL/../session_index.jsonl
    // by convention; injectable for tests.
    private let sessionIndexURL: URL
    // Hoisted to instance scope so the scanned-info cache survives across
    // refreshLocal polling cycles (~15s) — per-call allocation would force
    // every parent file to be re-scanned each cycle.
    private let reviewModelResolver: CodexReviewModelResolver

    init(
        sessionsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions"),
        archivedSessionsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/archived_sessions"),
        sessionIndexURL: URL? = nil
    ) {
        self.sessionsBaseURL = sessionsBaseURL
        self.archivedSessionsBaseURL = archivedSessionsBaseURL
        self.sessionIndexURL = sessionIndexURL
            ?? sessionsBaseURL.deletingLastPathComponent().appendingPathComponent("session_index.jsonl")
        self.reviewModelResolver = CodexReviewModelResolver()
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: sessionsBaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        JSONLEnumeration.collect(in: sessionsBaseURL) + JSONLEnumeration.collect(in: archivedSessionsBaseURL)
    }

    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] {
        guard FileManager.default.fileExists(atPath: sessionIndexURL.path) else { return [] }
        return [(path: sessionIndexURL.path, mtime: sessionIndexURL.fileMtime)]
    }

    // Archived rollouts are excluded from the active set: Codex's rename(2)-based
    // archiving sets destination mtime to the move time, which would otherwise
    // light up the 15s activity window on every auto-archive.
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] {
        JSONLEnumeration.collect(in: sessionsBaseURL)
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        reviewModelResolver.setAvailableFiles(files.map(\.path))

        var allMessages: [AssistantMessage] = []

        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                group.addTask {
                    (try? CodexFileParser.parseFile(
                        URL(fileURLWithPath: file.path),
                        reviewModelResolver: reviewModelResolver
                    )) ?? []
                }
            }
            for await messages in group {
                allMessages.append(contentsOf: messages)
            }
        }
        return allMessages
    }

    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        var latest: [String: SessionMeta] = [:]

        // Legacy source: rollout-internal thread_name_updated event_msg rows.
        // Covers older Codex versions and any archived sessions that predate the
        // session_index.jsonl migration.
        await withTaskGroup(of: [SessionMeta].self) { group in
            for file in files {
                group.addTask { CodexSessionTitleScanner.scan(URL(fileURLWithPath: file.path)) }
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

        // Authoritative source for newer Codex: ~/.codex/session_index.jsonl.
        // Always overwrite legacy-derived titles for the same session_id —
        // the index is maintained by the current Codex version and reflects
        // user-visible thread names.
        for meta in CodexSessionIndexScanner.scan(sessionIndexURL) {
            latest[meta.sessionId] = meta
        }

        return Array(latest.values)
    }

    // Merged single-pass variant: rollout files are walked once for both
    // messages (CodexFileParser) and legacy thread_name_updated titles.
    // session_index.jsonl (the authoritative title source for newer Codex)
    // is a separate file and stays a one-shot read after the rollout pass.
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        reviewModelResolver.setAvailableFiles(messageFiles.map(\.path))

        struct FileResult {
            let messages: [AssistantMessage]
            let meta: [SessionMeta]
        }

        var allMessages: [AssistantMessage] = []
        var latest: [String: SessionMeta] = [:]
        await withTaskGroup(of: FileResult.self) { group in
            for file in messageFiles {
                group.addTask {
                    if let result = try? CodexFileParser.parseFileAndMeta(
                        URL(fileURLWithPath: file.path),
                        reviewModelResolver: reviewModelResolver
                    ) {
                        return FileResult(messages: result.messages, meta: result.meta)
                    }
                    return FileResult(messages: [], meta: [])
                }
            }
            for await result in group {
                allMessages.append(contentsOf: result.messages)
                for meta in result.meta {
                    if let existing = latest[meta.sessionId], existing.capturedAt >= meta.capturedAt {
                        continue
                    }
                    latest[meta.sessionId] = meta
                }
            }
        }

        // Authoritative source overrides legacy titles from rollout files.
        for meta in CodexSessionIndexScanner.scan(sessionIndexURL) {
            latest[meta.sessionId] = meta
        }

        return (allMessages, Array(latest.values))
    }
}

private enum CodexSessionTitleScanner {
    static func scan(_ fileURL: URL) -> [SessionMeta] {
        // Fallback id when the file lacks a session_meta row: rollout files are
        // named <sessionId>.jsonl, so the stem uniquely identifies the session.
        var sessionId = fileURL.deletingPathExtension().lastPathComponent
        var results: [SessionMeta] = []
        JSONLEnumeration.forEachLine(in: fileURL) { lineData in
            guard let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return true }
            if let meta = processLine(json, sessionId: &sessionId) {
                results.append(meta)
            }
            return true
        }
        return results
    }

    private static func processLine(_ json: [String: Any], sessionId: inout String) -> SessionMeta? {
        let type = json["type"] as? String ?? ""

        if type == "session_meta",
           let payload = json["payload"] as? [String: Any],
           let id = payload["id"] as? String {
            sessionId = id
        }

        guard type == "event_msg",
              let payload = json["payload"] as? [String: Any],
              payload["type"] as? String == "thread_name_updated",
              let threadName = payload["thread_name"] as? String,
              !threadName.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        guard let parsed = parseTimestamp(
            json["timestamp"],
            formatterFull: TimestampFormatters.full,
            formatterBasic: TimestampFormatters.basic
        ) else { return nil }

        return SessionMeta(sessionId: sessionId, agent: .codex, title: threadName, capturedAt: parsed.timestamp)
    }
}

// Reads ~/.codex/session_index.jsonl — the title index newer Codex versions
// (>= 0.127) maintain alongside the rollout files. One JSON object per line:
//   {"id": "<uuid>", "thread_name": "<title>", "updated_at": "<iso8601>"}
// Authoritative for current Codex; overrides legacy thread_name_updated titles.
private enum CodexSessionIndexScanner {
    static func scan(_ indexURL: URL) -> [SessionMeta] {
        var results: [SessionMeta] = []
        JSONLEnumeration.forEachLine(in: indexURL) { lineData in
            if let meta = parseLine(lineData) {
                results.append(meta)
            }
            return true
        }
        return results
    }

    private static func parseLine(_ lineData: Data) -> SessionMeta? {
        guard lineData.count > 10,
              let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return nil }

        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        guard let threadName = json["thread_name"] as? String,
              !threadName.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        guard let parsed = parseTimestamp(
            json["updated_at"],
            formatterFull: TimestampFormatters.full,
            formatterBasic: TimestampFormatters.basic
        ) else { return nil }

        return SessionMeta(sessionId: id, agent: .codex, title: threadName, capturedAt: parsed.timestamp)
    }
}

private struct CodexFileParser {

    struct CumulativeTokens {
        var input: Int = 0
        var cachedInput: Int = 0
        var output: Int = 0
        var reasoningOutput: Int = 0
    }

    private let fileURL: URL
    private let fmtFull: ISO8601DateFormatter
    private let fmtBasic: ISO8601DateFormatter
    private var sessionId: String
    private var projectPath: String
    private var lastModel: String
    private var prevTotal: CumulativeTokens?
    private var messages: [AssistantMessage]
    private var titles: [SessionMeta]
    private let reviewModelResolver: CodexReviewModelResolver?

    init(fileURL: URL, reviewModelResolver: CodexReviewModelResolver?) {
        self.fileURL = fileURL
        // ISO8601DateFormatter is not Sendable; allocate once per file so makeMessage
        // doesn't pay the cost on every token-count event.
        self.fmtFull = TimestampFormatters.full
        self.fmtBasic = TimestampFormatters.basic
        self.sessionId = fileURL.deletingPathExtension().lastPathComponent
        self.projectPath = ""
        self.lastModel = ""
        self.prevTotal = nil
        self.messages = []
        self.titles = []
        self.reviewModelResolver = reviewModelResolver
    }

    static func parseFile(_ fileURL: URL, reviewModelResolver: CodexReviewModelResolver?) throws -> [AssistantMessage] {
        var parser = CodexFileParser(fileURL: fileURL, reviewModelResolver: reviewModelResolver)
        return try parser.run().messages
    }

    // Merged single-pass variant: extracts both messages and legacy
    // thread_name_updated titles in one file walk. Halves I/O + JSON
    // decode cost vs parseFile + CodexSessionTitleScanner.scan.
    static func parseFileAndMeta(
        _ fileURL: URL,
        reviewModelResolver: CodexReviewModelResolver?
    ) throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        var parser = CodexFileParser(fileURL: fileURL, reviewModelResolver: reviewModelResolver)
        let result = try parser.run()
        return (result.messages, result.titles)
    }

    private mutating func run() throws -> (messages: [AssistantMessage], titles: [SessionMeta]) {
        let handle = try FileHandle(forReadingFrom: fileURL)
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
                if !lineData.isEmpty, let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] {
                    processLine(json)
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty, let json = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
            processLine(json)
        }

        return (messages, titles)
    }

    private mutating func processLine(_ json: [String: Any]) {
        let type = json["type"] as? String ?? ""

        if type == "session_meta",
           let payload = json["payload"] as? [String: Any] {
            if let id = payload["id"] as? String { sessionId = id }
            if let cwd = payload["cwd"] as? String { projectPath = cwd }
            return
        }

        if type == "turn_context",
           let payload = json["payload"] as? [String: Any],
           let model = payload["model"] as? String, !model.isEmpty {
            lastModel = model
            return
        }

        // Legacy title source: thread_name_updated event_msg rows. Mirrors
        // CodexSessionTitleScanner.processLine so the merged walker produces
        // the same titles as the standalone scanner.
        if type == "event_msg",
           let payload = json["payload"] as? [String: Any],
           payload["type"] as? String == "thread_name_updated",
           let threadName = payload["thread_name"] as? String,
           !threadName.trimmingCharacters(in: .whitespaces).isEmpty,
           let parsed = parseTimestamp(json["timestamp"], formatterFull: fmtFull, formatterBasic: fmtBasic) {
            titles.append(SessionMeta(sessionId: sessionId, agent: .codex, title: threadName, capturedAt: parsed.timestamp))
        }

        guard type == "event_msg",
              let payload = json["payload"] as? [String: Any],
              payload["type"] as? String == "token_count" else { return }

        // Subagent token events double-count usage: the parent session's
        // token_count already aggregates subagent work, so emitting them
        // separately would inflate request_count and token totals.
        if let source = payload["source"] as? [String: Any], source["subagent"] != nil { return }

        let info = payload["info"] as? [String: Any] ?? [:]
        let rawModel = Self.extractModel(from: info, payload: payload, fallback: lastModel)
        let model = resolveModel(rawModel)
        let rawTimestampValue = json["timestamp"]

        if let totalUsage = info["total_token_usage"] as? [String: Any] {
            let current = CumulativeTokens(
                input: totalUsage["input_tokens"] as? Int ?? 0,
                // cached_input_tokens is the current field; cache_read_input_tokens is the pre-rename shape still emitted by older Codex versions.
                cachedInput: totalUsage["cached_input_tokens"] as? Int ?? totalUsage["cache_read_input_tokens"] as? Int ?? 0,
                output: totalUsage["output_tokens"] as? Int ?? 0,
                reasoningOutput: totalUsage["reasoning_output_tokens"] as? Int ?? 0
            )

            if let prev = prevTotal {
                // Codex emits cumulative counters; deltas are derived. max(0, ...) guards
                // against counter regressions on restart; min(delta-cached, delta-input)
                // enforces cached ⊆ input as an invariant.
                let deltaInput = max(0, current.input - prev.input)
                let deltaCached = max(0, min(current.cachedInput - prev.cachedInput, deltaInput))
                // reasoning ⊆ output: Codex bills reasoning tokens as output, mirroring OpenCode (see OpenCodeProvider.swift).
                let deltaOutput = max(0, current.output - prev.output) + max(0, current.reasoningOutput - prev.reasoningOutput)

                // Skip zero-delta events: Codex emits token_count heartbeats even when counters didn't move, and emitting them would inflate request_count.
                if deltaInput > 0 || deltaOutput > 0 {
                    emit(rawTimestampValue: rawTimestampValue, model: model,
                         inputTokens: max(0, deltaInput - deltaCached),
                         outputTokens: deltaOutput, cacheRead: deltaCached)
                }
            } else {
                if current.input > 0 || current.output > 0 {
                    emit(rawTimestampValue: rawTimestampValue, model: model,
                         inputTokens: max(0, current.input - current.cachedInput),
                         outputTokens: current.output + current.reasoningOutput,
                         cacheRead: current.cachedInput)
                }
            }

            prevTotal = current
        } else if let lastUsage = info["last_token_usage"] as? [String: Any] {
            let rawInput = lastUsage["input_tokens"] as? Int ?? 0
            let output = (lastUsage["output_tokens"] as? Int ?? 0) + (lastUsage["reasoning_output_tokens"] as? Int ?? 0)
            let cachedRead = lastUsage["cached_input_tokens"] as? Int ?? lastUsage["cache_read_input_tokens"] as? Int ?? 0

            if rawInput > 0 || output > 0 {
                emit(rawTimestampValue: rawTimestampValue, model: model,
                     inputTokens: max(0, rawInput - cachedRead),
                     outputTokens: output, cacheRead: cachedRead)
            }
        }
    }

    private mutating func emit(
        rawTimestampValue: Any?, model: String,
        inputTokens: Int, outputTokens: Int, cacheRead: Int
    ) {
        if let msg = makeMessage(
            rawTimestampValue: rawTimestampValue, model: model,
            inputTokens: inputTokens, outputTokens: outputTokens, cacheRead: cacheRead
        ) {
            messages.append(msg)
        }
    }

    private func resolveModel(_ model: String) -> String {
        if model == CodexReviewModelResolver.autoReviewModel {
            return reviewModelResolver?.model(forReviewFile: fileURL.path) ?? model
        }
        return model
    }

    // Precedence: info > metadata > payload > fallback. Each layer non-empty
    // checked because Codex sometimes emits model at only one layer.
    private static func extractModel(from info: [String: Any], payload: [String: Any], fallback: String) -> String {
        if let m = info["model"] as? String, !m.isEmpty { return m }
        if let m = info["model_name"] as? String, !m.isEmpty { return m }
        if let meta = info["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        if let m = payload["model"] as? String, !m.isEmpty { return m }
        if let meta = payload["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        if !fallback.isEmpty { return fallback }
        return "unknown"
    }

    private func makeMessage(
        rawTimestampValue: Any?, model: String,
        inputTokens: Int, outputTokens: Int, cacheRead: Int
    ) -> AssistantMessage? {
        guard let parsed = parseTimestamp(rawTimestampValue, formatterFull: fmtFull, formatterBasic: fmtBasic),
              !parsed.date.isEmpty else {
            return nil
        }

        // Codex emits timestamps as String / Double / Int depending on schema version;
        // stringify for dedupKey stability across types.
        let rawTimestamp: String
        if let ts = rawTimestampValue as? String {
            rawTimestamp = ts
        } else if let ts = rawTimestampValue as? Double {
            rawTimestamp = String(ts)
        } else if let ts = rawTimestampValue as? Int {
            rawTimestamp = String(ts)
        } else {
            rawTimestamp = ""
        }

        // Codex has no per-message id; this tuple uniquely identifies a token-count emission.
        // cacheCreation is omitted from the key: Codex never reports cache-creation tokens, so
        // hardcoding it to 0 below keeps the key stable.
        let dedupKey = [sessionId, rawTimestamp, model,
                        String(inputTokens), String(outputTokens),
                        String(cacheRead)].joined(separator: "|")

        return AssistantMessage(
            agent: .codex,
            date: parsed.date,
            hour: parsed.hour,
            sessionId: sessionId,
            projectPath: projectPath,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: 0,
            cacheReadTokens: cacheRead,
            dedupKey: dedupKey,
            filePath: fileURL.path,
            timestamp: parsed.timestamp
        )
    }
}
