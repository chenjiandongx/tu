import Foundation
import Observation
import SwiftUI

struct AppSettings: Codable {
    var username: String?
}

@MainActor
@Observable
final class SettingsStore {
    private static let path = appSupportFile("settings.json")
    // nonisolated so static pure helpers and constants can be read from any
    // context (incl. tests) without crossing the main actor.
    private nonisolated static let allowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
    // Keep handle short enough that the dotted User row stays visually
    // consistent with sibling rows (Date:, etc.) on the 48-char receipt.
    nonisolated static let maxUsernameLength = 20
    nonisolated static let defaultUsername = "vibe-coder"

    var username: String

    init() {
        let loaded = (try? Data(contentsOf: Self.path))
            .flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }?.username
        username = loaded ?? Self.defaultUsername
    }

    nonisolated static func sanitize(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(scalars).prefix(maxUsernameLength))
    }

    func updateUsername(_ raw: String) {
        let clean = Self.sanitize(raw)
        let resolved = clean.isEmpty ? Self.defaultUsername : clean
        guard resolved != username else { return }
        username = resolved
        // Sync write: payload is ~30 bytes; the main-thread block is
        // microseconds, not worth a Task.detached.
        let payload = AppSettings(username: clean.isEmpty ? nil : clean)
        let data = try? JSONEncoder().encode(payload)
        guard let data else { return }
        try? FileManager.default.createDirectory(
            at: Self.path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.path, options: [.atomic])
    }
}
