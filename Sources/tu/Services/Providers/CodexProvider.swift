import Foundation

struct CodexProvider: AgentProvider {
    let agent: Agent = .codex

    private let sessionsBaseURL: URL
    // Hardcoded independently of sessionsBaseURL to mirror upstream's independent
    // SESSIONS_SUBDIR / ARCHIVED_SESSIONS_SUBDIR constants in codex-rs/core/src/rollout/mod.rs.
    private let archivedSessionsBaseURL: URL

    init(
        sessionsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions"),
        archivedSessionsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/archived_sessions")
    ) {
        self.sessionsBaseURL = sessionsBaseURL
        self.archivedSessionsBaseURL = archivedSessionsBaseURL
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: sessionsBaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        collectJSONL(in: sessionsBaseURL) + collectJSONL(in: archivedSessionsBaseURL)
    }

    // Archived rollouts are excluded from the active set: Codex's rename(2)-based
    // archiving sets destination mtime to the move time, which would otherwise
    // light up the 15s activity window on every auto-archive.
    func enumerateActiveFiles() -> [(path: String, mtime: Int)] {
        collectJSONL(in: sessionsBaseURL)
    }

    private func collectJSONL(in dir: URL) -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }

        var allFiles: [(path: String, mtime: Int)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let mtime = Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
            allFiles.append((path: url.path, mtime: mtime))
        }
        return allFiles
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var allMessages: [AssistantMessage] = []
        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                group.addTask {
                    (try? CodexFileParser.parseFile(URL(fileURLWithPath: file.path))) ?? []
                }
            }
            for await messages in group {
                allMessages.append(contentsOf: messages)
            }
        }
        return allMessages
    }
}

private enum CodexFileParser {

    struct CumulativeTokens {
        var input: Int = 0
        var cachedInput: Int = 0
        var output: Int = 0
        var reasoningOutput: Int = 0
    }

    static func parseFile(_ fileURL: URL) throws -> [AssistantMessage] {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let filePath = fileURL.path

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var sessionId = fileURL.deletingPathExtension().lastPathComponent
        var projectPath = ""
        var lastModel = ""
        var messages: [AssistantMessage] = []
        var prevTotal: CumulativeTokens?
        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while true {
            let chunk = handle.readData(ofLength: 64 * 1024)
            if chunk.isEmpty && buffer.isEmpty { break }
            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: newline) {
                let lineData = buffer[..<newlineIndex]
                buffer = buffer[(newlineIndex + 1)...]
                if !lineData.isEmpty, let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] {
                    processLine(json, filePath: filePath, sessionId: &sessionId,
                                projectPath: &projectPath, lastModel: &lastModel,
                                prevTotal: &prevTotal, messages: &messages, fmtFull: fmtFull, fmtBasic: fmtBasic)
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty, let json = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
            processLine(json, filePath: filePath, sessionId: &sessionId,
                        projectPath: &projectPath, lastModel: &lastModel,
                        prevTotal: &prevTotal, messages: &messages, fmtFull: fmtFull, fmtBasic: fmtBasic)
        }

        return messages
    }

    private static func processLine(
        _ json: [String: Any],
        filePath: String,
        sessionId: inout String,
        projectPath: inout String,
        lastModel: inout String,
        prevTotal: inout CumulativeTokens?,
        messages: inout [AssistantMessage],
        fmtFull: ISO8601DateFormatter,
        fmtBasic: ISO8601DateFormatter
    ) {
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

        guard type == "event_msg",
              let payload = json["payload"] as? [String: Any],
              payload["type"] as? String == "token_count" else { return }

        // Skip subagent events
        if let source = payload["source"] as? [String: Any], source["subagent"] != nil { return }

        let info = payload["info"] as? [String: Any] ?? [:]
        let model = extractModel(from: info, payload: payload, fallback: lastModel)
        let rawTimestampValue = json["timestamp"]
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

        if let totalUsage = info["total_token_usage"] as? [String: Any] {
            let current = CumulativeTokens(
                input: totalUsage["input_tokens"] as? Int ?? 0,
                // cache_read_input_tokens is the renamed field in newer Codex schemas.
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
                let deltaOutput = max(0, current.output - prev.output) + max(0, current.reasoningOutput - prev.reasoningOutput)

                if deltaInput > 0 || deltaOutput > 0 {
                    if let msg = makeMessage(
                        rawTimestampValue: rawTimestampValue, rawTimestamp: rawTimestamp, filePath: filePath, sessionId: sessionId, projectPath: projectPath,
                        model: model, inputTokens: max(0, deltaInput - deltaCached),
                        outputTokens: deltaOutput, cacheCreation: 0, cacheRead: deltaCached,
                        fmtFull: fmtFull, fmtBasic: fmtBasic
                    ) {
                        messages.append(msg)
                    }
                }
            } else {
                if current.input > 0 || current.output > 0 {
                    let fresh = max(0, current.input - current.cachedInput)
                    if let msg = makeMessage(
                        rawTimestampValue: rawTimestampValue, rawTimestamp: rawTimestamp, filePath: filePath, sessionId: sessionId, projectPath: projectPath,
                        model: model, inputTokens: fresh,
                        outputTokens: current.output + current.reasoningOutput,
                        cacheCreation: 0, cacheRead: current.cachedInput,
                        fmtFull: fmtFull, fmtBasic: fmtBasic
                    ) {
                        messages.append(msg)
                    }
                }
            }

            prevTotal = current
        } else if let lastUsage = info["last_token_usage"] as? [String: Any] {
            let rawInput = lastUsage["input_tokens"] as? Int ?? 0
            let output = (lastUsage["output_tokens"] as? Int ?? 0) + (lastUsage["reasoning_output_tokens"] as? Int ?? 0)
            let cachedRead = lastUsage["cached_input_tokens"] as? Int ?? lastUsage["cache_read_input_tokens"] as? Int ?? 0

            if rawInput > 0 || output > 0 {
                if let msg = makeMessage(
                    rawTimestampValue: rawTimestampValue, rawTimestamp: rawTimestamp, filePath: filePath, sessionId: sessionId, projectPath: projectPath,
                    model: model, inputTokens: max(0, rawInput - cachedRead),
                    outputTokens: output, cacheCreation: 0, cacheRead: cachedRead,
                    fmtFull: fmtFull, fmtBasic: fmtBasic
                ) {
                    messages.append(msg)
                }
            }
        }
    }

    private static func extractModel(from info: [String: Any], payload: [String: Any], fallback: String) -> String {
        if let m = info["model"] as? String, !m.isEmpty { return m }
        if let m = info["model_name"] as? String, !m.isEmpty { return m }
        if let meta = info["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        if let m = payload["model"] as? String, !m.isEmpty { return m }
        if let meta = payload["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        if !fallback.isEmpty { return fallback }
        return "unknown"
    }

    private static func makeMessage(
        rawTimestampValue: Any?, rawTimestamp: String, filePath: String, sessionId: String, projectPath: String, model: String,
        inputTokens: Int, outputTokens: Int, cacheCreation: Int, cacheRead: Int,
        fmtFull: ISO8601DateFormatter, fmtBasic: ISO8601DateFormatter
    ) -> AssistantMessage? {
        guard let parsed = parseTimestamp(rawTimestampValue, formatterFull: fmtFull, formatterBasic: fmtBasic),
              !parsed.date.isEmpty else {
            return nil
        }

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
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: dedupKey,
            filePath: filePath,
            timestamp: parsed.timestamp
        )
    }
}
