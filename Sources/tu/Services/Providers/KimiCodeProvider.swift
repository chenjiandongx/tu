import Foundation

// JSONSerialization + [String: Any] parsing is deliberate, not a smell.
// Codable was benchmarked and rejected — per-key decode overhead doesn't
// fit the budget for these high-volume JSONL parsers. Do not refactor.

// Kimi Code writes one append-only wire.jsonl event stream per agent under
// ~/.kimi-code/sessions/wd_<workspace>/session_<uuid>/agents/<agentId>/.
// Only `usage.record` events are consumed (one per LLM request); summing them
// matches Kimi's own session accounting, so usageScope (turn vs background)
// needs no special-casing. Wire format: MoonshotAI/kimi-code,
// packages/agent-core-v2/src/session/usage.
struct KimiCodeProvider: AgentProvider {
    let agent: Agent = .kimiCode

    private let sessionsBaseURL: URL

    init(sessionsBaseURL: URL? = nil) {
        self.sessionsBaseURL = sessionsBaseURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".kimi-code/sessions")
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: sessionsBaseURL.path)
    }

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let workspaceDirs = try? fm.contentsOfDirectory(at: sessionsBaseURL, includingPropertiesForKeys: nil) else { return [] }
        // session_index.jsonl sits at the base, one level above the wd_* dirs,
        // so the per-workspace sweep never picks it up.
        return workspaceDirs
            .filter(\.hasDirectoryPath)
            .flatMap { JSONLEnumeration.collect(in: $0) }
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var results: [AssistantMessage] = []
        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                group.addTask {
                    FileParser.parseFile(URL(fileURLWithPath: file.path))
                }
            }
            for await messages in group {
                results.append(contentsOf: messages)
            }
        }
        return results
    }

    func enumerateSessionMetaFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let workspaceDirs = try? fm.contentsOfDirectory(at: sessionsBaseURL, includingPropertiesForKeys: nil) else { return [] }
        var results: [(path: String, mtime: Int)] = []
        for workspace in workspaceDirs where workspace.hasDirectoryPath {
            guard let sessionDirs = try? fm.contentsOfDirectory(at: workspace, includingPropertiesForKeys: nil) else { continue }
            for session in sessionDirs where session.hasDirectoryPath {
                let stateURL = session.appendingPathComponent("state.json")
                if fm.fileExists(atPath: stateURL.path) {
                    results.append((path: stateURL.path, mtime: stateURL.fileMtime))
                }
            }
        }
        return results
    }

    // The default parseFilesAndMeta passes messageFiles + metadataFiles here;
    // the extension filter keeps the interleaved wire.jsonl paths out.
    func parseSessionMeta(_ files: [(path: String, mtime: Int)]) async throws -> [SessionMeta] {
        var results: [SessionMeta] = []
        await withTaskGroup(of: SessionMeta?.self) { group in
            for file in files where URL(fileURLWithPath: file.path).pathExtension == "json" {
                let path = file.path
                let mtime = TimeInterval(file.mtime)
                group.addTask {
                    SessionMetaScanner.scan(URL(fileURLWithPath: path), fileMtime: mtime)
                }
            }
            for await meta in group {
                if let meta { results.append(meta) }
            }
        }
        return results
    }
}

private enum FileParser {
    static func parseFile(_ url: URL) -> [AssistantMessage] {
        // Session id from the enclosing `session_<uuid>` directory and agent id
        // from `agents/<agentId>` — both derived from the wire path so subagent
        // wires can't collide in the dedup key and no index lookup is needed.
        // wire.jsonl → agents/<agentId> → agents → session_<uuid>
        let agentDir = url.deletingLastPathComponent()
        let agentId = agentDir.lastPathComponent
        let sessionDir = agentDir.deletingLastPathComponent().deletingLastPathComponent()
        let sessionDirName = sessionDir.lastPathComponent
        let sessionId = sessionDirName.hasPrefix("session_")
            ? String(sessionDirName.dropFirst("session_".count))
            : sessionDirName
        let projectPath = (try? sessionCWD(sessionDir)) ?? ""

        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var messages: [AssistantMessage] = []
        JSONLEnumeration.forEachLine(in: url) { data in
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["type"] as? String == "usage.record",
                  let usage = json["usage"] as? [String: Any]
            else { return true }

            let input = usage["inputOther"] as? Int ?? 0
            let output = usage["output"] as? Int ?? 0
            // inputCacheRead is optional in upstream TokenUsage — absent from
            // records written by older versions.
            let cacheRead = usage["inputCacheRead"] as? Int ?? 0
            let cacheCreation = usage["inputCacheCreation"] as? Int ?? 0
            guard input + cacheRead + cacheCreation + output > 0 else { return true }

            guard let parsed = parseTimestamp(json["time"], formatterFull: fmtFull, formatterBasic: fmtBasic) else { return true }

            let model = json["model"] as? String ?? "unknown"

            // Usage records carry no per-row id; this tuple uniquely identifies
            // an emission and stays stable across re-parses (Codex pattern).
            let dedupKey = [sessionId, agentId, stringify(json["time"]), model,
                            String(input), String(output), String(cacheRead), String(cacheCreation)]
                .joined(separator: "|")

            messages.append(AssistantMessage(
                agent: .kimiCode,
                date: parsed.date,
                hour: parsed.hour,
                sessionId: sessionId,
                projectPath: projectPath,
                model: model,
                inputTokens: input,
                outputTokens: output,
                cacheCreationTokens: cacheCreation,
                cacheReadTokens: cacheRead,
                dedupKey: dedupKey,
                filePath: url.path,
                timestamp: parsed.timestamp
            ))
            return true
        }
        return messages
    }

    // The rewritable session_index.jsonl is deliberately not consulted — the
    // per-session state.json is the stable source for the working directory.
    private static func sessionCWD(_ sessionDir: URL) throws -> String {
        let data = try Data(contentsOf: sessionDir.appendingPathComponent("state.json"))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["cwd"] as? String) ?? ""
    }

    // Kimi writes `time` as epoch-ms number; stringify for dedupKey stability
    // across numeric JSON representations (same rationale as CodexProvider).
    private static func stringify(_ value: Any?) -> String {
        if let ts = value as? Double { return String(ts) }
        if let ts = value as? Int { return String(ts) }
        if let ts = value as? String { return ts }
        return ""
    }
}

private enum SessionMetaScanner {
    static func scan(_ url: URL, fileMtime: TimeInterval) -> SessionMeta? {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = json["title"] as? String, !title.isEmpty
        else { return nil }
        // Strip the session_ prefix the same way FileParser does so titles
        // join against message rows on the bare session id.
        let rawId = json["id"] as? String ?? url.deletingLastPathComponent().lastPathComponent
        let sessionId = rawId.hasPrefix("session_") ? String(rawId.dropFirst("session_".count)) : rawId
        // updatedAt is epoch ms; file mtime (seconds) is the fallback when absent.
        let capturedAt = (json["updatedAt"] as? Double).map { $0 / 1000 } ?? fileMtime
        return SessionMeta(sessionId: sessionId, agent: .kimiCode, title: title, capturedAt: capturedAt)
    }
}
