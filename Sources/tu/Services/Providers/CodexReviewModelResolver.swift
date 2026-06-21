import Foundation
import os

// Resolves the `codex-auto-review` placeholder model that Codex writes into
// review/subagent token_count events to the parent session's real model.
final class CodexReviewModelResolver: Sendable {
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
        // Pushed by CodexProvider at the start of each refresh cycle. Drives
        // pathBySessionId; cleared on change so new sessions are picked up.
        var availableFiles: [String] = []
        var pathBySessionId: [String: String]?
        // Survives across cycles — parent_thread_id and model are emitted in
        // the first few rows of a rollout and don't change, so a stale entry
        // is always benign.
        var infoByPath: [String: SessionModelInfo] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    init() {}

    func setAvailableFiles(_ files: [String]) {
        state.withLock {
            if $0.availableFiles != files {
                $0.availableFiles = files
                $0.pathBySessionId = nil
            }
        }
    }

    // Returns nil if the review has no parent link or the parent file can't
    // be found — caller falls back to the raw autoReview placeholder.
    func model(forReviewFile path: String) -> String? {
        let info = cachedInfo(for: path)
        guard let parentThreadId = info.parentThreadId,
              let parentPath = pathBySessionId()[parentThreadId] else { return nil }
        return cachedInfo(for: parentPath).model
    }

    private func pathBySessionId() -> [String: String] {
        if let cached = state.withLock({ $0.pathBySessionId }) {
            return cached
        }

        let files = state.withLock { $0.availableFiles }
        var index = [String: String]()
        for path in files {
            if let sessionId = Self.sessionIdFromFilename(path) {
                index[sessionId] = path
            }
        }
        // Bind to an immutable let so the @Sendable withLock closure can capture it.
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

    // UUID shape 8-4-4-4-12 → 4 dashes inside the trailing 36 chars of the stem.
    private static func sessionIdFromFilename(_ path: String) -> String? {
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        guard stem.count >= 36 else { return nil }
        let suffix = String(stem.suffix(36))
        return suffix.filter { $0 == "-" }.count == 4 ? suffix : nil
    }
}
