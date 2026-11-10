import Foundation

// JSONSerialization + [String: Any] parsing is deliberate, not a smell.
// Codable was benchmarked and rejected — per-key decode overhead doesn't
// fit the budget for these high-volume JSONL parsers. Do not refactor.

// DeepSeek Harness (dsh) writes one append-only event log per session under
// ~/.dsh/sessions/<encoded-cwd>--/session-<uuid>/. Current format is
// session.v4.jsonl.zstd; a plain session.v4.jsonl exists when the writer
// runs without zstd. Usage rides assistant/message events (one per LLM
// request), the leading session header carries the cwd, and session/title
// events carry the display title — all in the same file. inputTokens is the
// uncached input bucket (excludes cache reads), matching Claude's semantics.
// Older v1–v3 formats are skipped by the exact filename match.
struct DSHProvider: AgentProvider {
    let agent: Agent = .dsh

    private let sessionsBaseURL: URL

    init(sessionsBaseURL: URL? = nil) {
        self.sessionsBaseURL = sessionsBaseURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".dsh/sessions")
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: sessionsBaseURL.path)
    }

    // Compressed variant first: it is what the desktop app writes; the plain
    // file is only a fallback, and one path per session keeps mtime-based
    // change tracking stable.
    private static let dataFileNames = ["session.v4.jsonl.zstd", "session.v4.jsonl"]

    func enumerateFiles() -> [(path: String, mtime: Int)] {
        let fm = FileManager.default
        guard let cwdDirs = try? fm.contentsOfDirectory(at: sessionsBaseURL, includingPropertiesForKeys: nil) else { return [] }
        var results: [(path: String, mtime: Int)] = []
        for cwdDir in cwdDirs where cwdDir.hasDirectoryPath {
            guard let sessionDirs = try? fm.contentsOfDirectory(at: cwdDir, includingPropertiesForKeys: nil) else { continue }
            for sessionDir in sessionDirs where sessionDir.hasDirectoryPath {
                for name in Self.dataFileNames {
                    let url = sessionDir.appendingPathComponent(name)
                    guard fm.fileExists(atPath: url.path) else { continue }
                    results.append((path: url.path, mtime: url.fileMtime))
                    break
                }
            }
        }
        return results
    }

    func parseFiles(_ files: [(path: String, mtime: Int)]) async throws -> [AssistantMessage] {
        var results: [AssistantMessage] = []
        await withTaskGroup(of: [AssistantMessage].self) { group in
            for file in files {
                group.addTask {
                    FileParser.parseFile(URL(fileURLWithPath: file.path)).messages
                }
            }
            for await messages in group {
                results.append(contentsOf: messages)
            }
        }
        return results
    }

    // Decompression dominates the parse cost, so messages and titles share a
    // single pass over each file instead of the default two-pass fallback.
    func parseFilesAndMeta(
        messageFiles: [(path: String, mtime: Int)],
        metadataFiles: [(path: String, mtime: Int)]
    ) async throws -> (messages: [AssistantMessage], meta: [SessionMeta]) {
        var messages: [AssistantMessage] = []
        var metas: [SessionMeta] = []
        await withTaskGroup(of: FileParser.Result.self) { group in
            for file in messageFiles {
                group.addTask {
                    FileParser.parseFile(URL(fileURLWithPath: file.path))
                }
            }
            for await parsed in group {
                messages.append(contentsOf: parsed.messages)
                if let meta = parsed.meta { metas.append(meta) }
            }
        }
        return (messages, metas)
    }
}

// `session-<uuid>` directory names carry the prefix; rows and titles join on
// the bare uuid.
private func bareSessionId(_ raw: String) -> String {
    raw.hasPrefix("session-") ? String(raw.dropFirst("session-".count)) : raw
}

private enum FileParser {
    struct Result: Sendable {
        var messages: [AssistantMessage] = []
        var meta: SessionMeta?
    }

    static func parseFile(_ url: URL) -> Result {
        // The desktop app rewrites session files via temp-file rename; a read
        // racing the swap yields missing or truncated bytes, treated as empty.
        guard let raw = try? Data(contentsOf: url) else { return Result() }
        let data = url.pathExtension == "zstd" ? ZstdDecoder.decompress(raw) : raw
        guard let data else { return Result() }

        let sessionId = bareSessionId(url.deletingLastPathComponent().lastPathComponent)
        let fmtFull = TimestampFormatters.full
        let fmtBasic = TimestampFormatters.basic

        var result = Result()
        var projectPath = ""

        JSONLEnumeration.forEachLine(in: data) { line in
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return true }
            let type = json["type"] as? String

            if type == "session" {
                if let cwd = json["cwd"] as? String { projectPath = cwd }
            } else if type == "session/title" {
                if let payload = json["data"] as? [String: Any],
                   let title = payload["title"] as? String, !title.isEmpty,
                   let parsed = parseTimestamp(json["time"], formatterFull: fmtFull, formatterBasic: fmtBasic) {
                    // Events are append-ordered, so the last row wins.
                    result.meta = SessionMeta(sessionId: sessionId, agent: .dsh, title: title, capturedAt: parsed.timestamp)
                }
            } else if type == "assistant/message" {
                guard let payload = json["data"] as? [String: Any],
                      let usage = payload["usage"] as? [String: Any],
                      let message = payload["message"] as? [String: Any],
                      let parsed = parseTimestamp(json["time"], formatterFull: fmtFull, formatterBasic: fmtBasic)
                else { return true }

                let input = usage["inputTokens"] as? Int ?? 0
                let output = usage["outputTokens"] as? Int ?? 0
                let cacheRead = usage["cacheReadTokens"] as? Int ?? 0
                let cacheWrite = usage["cacheWriteTokens"] as? Int ?? 0
                guard input + output + cacheRead + cacheWrite > 0 else { return true }

                let model = (message["source"] as? [String: Any])?["model"] as? String ?? "unknown"

                // Usage rows carry no upstream id; this tuple uniquely
                // identifies an emission and stays stable across re-parses
                // (Kimi pattern — dsh `seq` renumbers when files are
                // rewritten, so it is deliberately not part of the key).
                let dedupKey = [sessionId, stringifyTimestamp(json["time"]), model,
                                String(input), String(output), String(cacheRead), String(cacheWrite)]
                    .joined(separator: "|")

                result.messages.append(AssistantMessage(
                    agent: .dsh,
                    date: parsed.date,
                    hour: parsed.hour,
                    sessionId: sessionId,
                    projectPath: projectPath,
                    model: model,
                    inputTokens: input,
                    outputTokens: output,
                    cacheCreationTokens: cacheWrite,
                    cacheReadTokens: cacheRead,
                    dedupKey: dedupKey,
                    filePath: url.path,
                    timestamp: parsed.timestamp
                ))
            }
            return true
        }
        return result
    }
}
