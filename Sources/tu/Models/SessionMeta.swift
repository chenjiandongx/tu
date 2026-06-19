import Foundation

// `capturedAt` semantics differ per provider because each upstream writes
// titles at a different layer:
//   - Claude Code: file mtime. ai-title rows carry no timestamp, so the file's
//     last-modified time is the closest proxy for "when this title was set".
//   - Codex: event_msg.timestamp of the thread_name_updated row (real event time).
//   - OpenCode: session.time_updated (real session-level mtime).
// Used only as a cross-row tiebreaker for last-write-wins dedup; not surfaced
// in the UI. Don't read it as a precise "captured at" instant across providers.
struct SessionMeta: Sendable {
    let sessionId: String
    let agent: Agent
    let title: String
    let capturedAt: TimeInterval
}
