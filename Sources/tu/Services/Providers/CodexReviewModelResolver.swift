import Foundation
import os

// Resolves the `codex-auto-review` placeholder model that Codex writes into
// review/subagent token_count events to the parent session's real model.
// Lives on CodexProvider so caches survive across refreshLocal polling cycles
// (~15s) — per-call allocation discarded caches every tick and forced every
// parent file to be re-scanned each cycle.
final class CodexReviewModelResolver: Sendable {
    typealias FileEntry = (path: String, mtime: Int)

    // Codex emits this string in token_count events for review/subagent
    // sessions; the actual model lives in the parent session. The parser
    // dispatches on this constant to decide whether to invoke resolution.
    static let autoReviewModel = "codex-auto-review"

    // Scanned metadata for a single session file. parentThreadId is populated
    // when scanning a review session, model when scanning a normal parent.
    private struct SessionModelInfo: Sendable {
        var parentThreadId: String?
        var model: String?
    }

    private struct State: Sendable {
        var allFiles: [FileEntry]?
        var pathBySessionId: [String: FileEntry]?
        var infoByPath: [String: SessionModelInfo] = [:]
        // Memoized ANSWER per review file. Without this, every token_count
        // event in a review session re-runs the parent lookup.
        var resolvedModelByPath: [String: String?] = [:]
    }

    private let allFilesProvider: @Sendable () -> [FileEntry]
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(allFilesProvider: @escaping @Sendable () -> [FileEntry]) {
        self.allFilesProvider = allFilesProvider
    }

    // Scans the review file (cached) for parent_thread_id, looks up the parent
    // file's model. Returns nil if the review has no parent link or the parent
    // file can't be found — caller falls back to the raw autoReview placeholder.
    func model(forReviewFile path: String) -> String? {
        if let cached = state.withLock({ $0.resolvedModelByPath[path] }) {
            return cached
        }
        let info = cachedInfo(for: path)
        let resolved = explicitParentModel(for: info)
        state.withLock { $0.resolvedModelByPath[path] = resolved }
        return resolved
    }

    private func explicitParentModel(for info: SessionModelInfo) -> String? {
        guard let parentThreadId = info.parentThreadId,
              let parent = pathBySessionId()[parentThreadId] else { return nil }
        return cachedInfo(for: parent.path).model
    }

    // Reads only the session_meta + turn_context rows needed to identify the
    // session's parent link or model. Early-exits once either is in hand.
    private func scanFile(_ fileURL: URL) -> SessionModelInfo {
        var info = SessionModelInfo(parentThreadId: nil, model: nil)
        JSONLEnumeration.forEachLine(in: fileURL) { lineData in
            guard let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return true }
            Self.processLine(json, info: &info)
            return !Self.hasEnoughModelContext(info)
        }
        return info
    }

    private static func processLine(_ json: [String: Any], info: inout SessionModelInfo) {
        guard let payload = json["payload"] as? [String: Any] else { return }

        switch json["type"] as? String {
        case "session_meta":
            if let parentThreadId = payload["parent_thread_id"] as? String, !parentThreadId.isEmpty {
                info.parentThreadId = parentThreadId
            }
        case "turn_context":
            if info.model == nil,
               let model = payload["model"] as? String,
               !model.isEmpty,
               model != autoReviewModel {
                info.model = model
            }
        default:
            return
        }
    }

    private static func hasEnoughModelContext(_ info: SessionModelInfo) -> Bool {
        info.parentThreadId != nil || info.model != nil
    }

    private func allFiles() -> [FileEntry] {
        if let cached = state.withLock({ $0.allFiles }) {
            return cached
        }

        let loaded = allFilesProvider()
        return state.withLock {
            if $0.allFiles == nil {
                $0.allFiles = loaded
            }
            return $0.allFiles ?? loaded
        }
    }

    private func pathBySessionId() -> [String: FileEntry] {
        if let cached = state.withLock({ $0.pathBySessionId }) {
            return cached
        }

        var index = [String: FileEntry]()
        for file in allFiles() {
            guard let sessionId = Self.sessionIdFromFilename(file.path) else { continue }
            index[sessionId] = file
        }
        let builtIndex = index

        return state.withLock {
            if $0.pathBySessionId == nil {
                $0.pathBySessionId = builtIndex
            }
            return $0.pathBySessionId ?? builtIndex
        }
    }

    private func cachedInfo(for path: String) -> SessionModelInfo {
        if let cached = state.withLock({ $0.infoByPath[path] }) {
            return cached
        }

        let scanned = scanFile(URL(fileURLWithPath: path))
        return state.withLock {
            if let cached = $0.infoByPath[path] {
                return cached
            }
            $0.infoByPath[path] = scanned
            return scanned
        }
    }

    // Extracts the trailing UUID from `rollout-<ts>-<uuid>.jsonl`. UUID shape
    // 8-4-4-4-12 → 4 dashes inside the trailing 36 chars.
    private static func sessionIdFromFilename(_ path: String) -> String? {
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        guard stem.count >= 36 else { return nil }
        let suffix = String(stem.suffix(36))
        return suffix.filter { $0 == "-" }.count == 4 ? suffix : nil
    }
}
