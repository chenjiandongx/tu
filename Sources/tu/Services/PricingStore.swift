import Foundation

// App Support overrides of the bundled pricing config (Pricing.json and
// PricingAliases.json). Plain `final class: Sendable` (only `let` storage);
// file APIs used here are thread-safe, so no internal locking is needed.
final class PricingStore: Sendable {
    static let shared = PricingStore()
    private let url: URL
    private let aliasesURL: URL

    init(url: URL? = nil, aliasesURL: URL? = nil) {
        self.url = url ?? appSupportFile("pricing.json")
        self.aliasesURL = aliasesURL ?? appSupportFile("pricing-aliases.json")
    }

    func load() -> [String: ModelPricing]? {
        guard let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: ModelPricing].self, from: data)
        else { return nil }
        return entries
    }

    // Bare-name → pricing-key alias overrides. Hand-edited and read-only for
    // the app — PricingSyncer never touches this file, so aliases survive
    // pricing refreshes. Nil when missing or corrupt.
    func loadAliases() -> [String: String]? {
        guard let data = try? Data(contentsOf: aliasesURL),
              let entries = try? JSONDecoder().decode([String: String].self, from: data)
        else { return nil }
        return entries
    }

    // Encode on the caller, atomic write on a utility-priority detached task.
    // Throws propagate to the caller.
    func save(_ table: [String: ModelPricing]) async throws {
        let data = try JSONEncoder().encode(table)
        let url = self.url
        try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
        }.value
    }

    var lastModified: Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.modificationDate] as? Date
    }

    // Bundled Pricing.json mtime — the fallback shown in Settings before the
    // user triggers a refresh (no App Support file yet).
    var bundledLastModified: Date? {
        let bundled = Bundle.module.url(forResource: "Pricing", withExtension: "json")
            ?? Bundle.main.url(forResource: "Pricing", withExtension: "json")
        guard let bundled else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: bundled.path)
        return attrs?[.modificationDate] as? Date
    }
}
