import Foundation

struct CodexProvider: AgentProvider {
    let agent: Agent = .codex

    private let sessionsBaseURL: URL

    init(sessionsBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")) {
        self.sessionsBaseURL = sessionsBaseURL
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: sessionsBaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: sessionsBaseURL, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }

        var allFiles: [(path: String, mtime: Int)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let mtime = Int((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
            allFiles.append((path: url.path, mtime: mtime))
        }
        return allFiles
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var allEvents: [CodexFileParser.ParsedEvent] = []
        await withTaskGroup(of: [CodexFileParser.ParsedEvent].self) { group in
            for file in files {
                group.addTask {
                    (try? CodexFileParser.parseFile(URL(fileURLWithPath: file.path))) ?? []
                }
            }
            for await events in group {
                allEvents.append(contentsOf: events)
            }
        }

        return allEvents.map { event in
            let key = [
                event.sessionId, event.rawTimestamp, event.msg.model,
                String(event.msg.inputTokens), String(event.msg.outputTokens),
                String(event.msg.cacheReadTokens)
            ].joined(separator: "|")
            return AssistantMessage(
                agent: event.msg.agent,
                date: event.msg.date,
                sessionId: event.msg.sessionId,
                projectPath: event.msg.projectPath,
                model: event.msg.model,
                inputTokens: event.msg.inputTokens,
                outputTokens: event.msg.outputTokens,
                cacheCreationTokens: event.msg.cacheCreationTokens,
                cacheReadTokens: event.msg.cacheReadTokens,
                dedupKey: key,
                filePath: event.filePath
            )
        }
    }
}

private enum CodexFileParser {

    struct ParsedEvent {
        let rawTimestamp: String
        let sessionId: String
        let filePath: String
        let msg: AssistantMessage
    }

    struct CumulativeTokens {
        var input: Int = 0
        var cachedInput: Int = 0
        var output: Int = 0
        var reasoningOutput: Int = 0
    }

    static func parseFile(_ fileURL: URL) throws -> [ParsedEvent] {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let filePath = fileURL.path

        var sessionId = fileURL.deletingPathExtension().lastPathComponent
        var projectPath = ""
        var events: [ParsedEvent] = []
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
                    processLine(json, filePath: filePath, sessionId: &sessionId, projectPath: &projectPath, prevTotal: &prevTotal, events: &events)
                }
            }

            if chunk.isEmpty { break }
        }

        if !buffer.isEmpty, let json = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
            processLine(json, filePath: filePath, sessionId: &sessionId, projectPath: &projectPath, prevTotal: &prevTotal, events: &events)
        }

        return events
    }

    private static func processLine(
        _ json: [String: Any],
        filePath: String,
        sessionId: inout String,
        projectPath: inout String,
        prevTotal: inout CumulativeTokens?,
        events: inout [ParsedEvent]
    ) {
        let type = json["type"] as? String ?? ""

        if type == "session_meta",
           let payload = json["payload"] as? [String: Any] {
            if let id = payload["id"] as? String { sessionId = id }
            if let cwd = payload["cwd"] as? String { projectPath = cwd }
            return
        }

        guard type == "event_msg",
              let payload = json["payload"] as? [String: Any],
              payload["type"] as? String == "token_count" else { return }

        // Skip subagent events
        if let source = payload["source"] as? [String: Any], source["subagent"] != nil { return }

        let info = payload["info"] as? [String: Any] ?? [:]
        let model = extractModel(from: info, payload: payload)
        let rawTimestamp: String
        if let ts = json["timestamp"] as? String {
            rawTimestamp = ts
        } else if let ts = json["timestamp"] as? Double {
            rawTimestamp = String(ts)
        } else if let ts = json["timestamp"] as? Int {
            rawTimestamp = String(ts)
        } else {
            rawTimestamp = ""
        }

        if let totalUsage = info["total_token_usage"] as? [String: Any] {
            let current = CumulativeTokens(
                input: totalUsage["input_tokens"] as? Int ?? 0,
                cachedInput: totalUsage["cached_input_tokens"] as? Int ?? totalUsage["cache_read_input_tokens"] as? Int ?? 0,
                output: totalUsage["output_tokens"] as? Int ?? 0,
                reasoningOutput: totalUsage["reasoning_output_tokens"] as? Int ?? 0
            )

            if let prev = prevTotal {
                let deltaInput = max(0, current.input - prev.input)
                let deltaCached = max(0, min(current.cachedInput - prev.cachedInput, deltaInput))
                let deltaOutput = max(0, current.output - prev.output) + max(0, current.reasoningOutput - prev.reasoningOutput)

                if deltaInput > 0 || deltaOutput > 0 {
                    if let msg = makeMessage(
                        date: rawTimestamp, sessionId: sessionId, projectPath: projectPath,
                        model: model, inputTokens: max(0, deltaInput - deltaCached),
                        outputTokens: deltaOutput, cacheCreation: 0, cacheRead: deltaCached
                    ) {
                        events.append(ParsedEvent(rawTimestamp: rawTimestamp, sessionId: sessionId, filePath: filePath, msg: msg))
                    }
                }
            } else {
                // First event: emit tokens as-is
                if current.input > 0 || current.output > 0 {
                    let fresh = max(0, current.input - current.cachedInput)
                    if let msg = makeMessage(
                        date: rawTimestamp, sessionId: sessionId, projectPath: projectPath,
                        model: model, inputTokens: fresh,
                        outputTokens: current.output + current.reasoningOutput,
                        cacheCreation: 0, cacheRead: current.cachedInput
                    ) {
                        events.append(ParsedEvent(rawTimestamp: rawTimestamp, sessionId: sessionId, filePath: filePath, msg: msg))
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
                    date: rawTimestamp, sessionId: sessionId, projectPath: projectPath,
                    model: model, inputTokens: max(0, rawInput - cachedRead),
                    outputTokens: output, cacheCreation: 0, cacheRead: cachedRead
                ) {
                    events.append(ParsedEvent(rawTimestamp: rawTimestamp, sessionId: sessionId, filePath: filePath, msg: msg))
                }
            }
        }
    }

    private static func extractModel(from info: [String: Any], payload: [String: Any]) -> String {
        if let m = info["model"] as? String, !m.isEmpty { return m }
        if let m = info["model_name"] as? String, !m.isEmpty { return m }
        if let meta = info["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        if let m = payload["model"] as? String, !m.isEmpty { return m }
        if let meta = payload["metadata"] as? [String: Any], let m = meta["model"] as? String, !m.isEmpty { return m }
        return "unknown"
    }

    private static func makeMessage(
        date: String, sessionId: String, projectPath: String, model: String,
        inputTokens: Int, outputTokens: Int, cacheCreation: Int, cacheRead: Int
    ) -> AssistantMessage? {
        let dateStr: String
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let dt = fmt.date(from: date) {
            dateStr = dateString(from: dt)
        } else if let ts = Double(date), ts > 0 {
            let interval = ts > 1_000_000_000_000 ? ts / 1000 : ts
            dateStr = dateString(from: Date(timeIntervalSince1970: interval))
        } else {
            return nil
        }
        guard !dateStr.isEmpty else { return nil }

        return AssistantMessage(
            agent: .codex,
            date: dateStr,
            sessionId: sessionId,
            projectPath: projectPath,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: "",
            filePath: ""
        )
    }

    private static func dateString(from date: Date) -> String {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day else { return "" }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}
