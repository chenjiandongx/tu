import Foundation

// App Support override of the bundled Pricing.json. Plain `final class: Sendable`
// (only `let` storage) mirrors QuotaCache; the file APIs used here are all
// thread-safe, so no internal locking is needed.
final class PricingStore: Sendable {
    static let shared = PricingStore()
    private let url: URL

    init(url: URL? = nil) {
        self.url = url ?? appSupportFile("pricing.json")
    }

    func load() -> [String: ModelPricing]? {
        guard let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: ModelPricing].self, from: data)
        else { return nil }
        return entries
    }

    // Encode on the caller, atomic write on a utility-priority detached task
    // — mirrors QuotaCache.save. Throws propagate to the caller.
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
}
