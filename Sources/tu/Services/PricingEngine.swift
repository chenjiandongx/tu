import Foundation
import os

struct ModelPricing: Codable, Sendable, Equatable {
    let input: Double
    let output: Double
    let cacheCreation: Double
    let cacheRead: Double

    func cost(input: Int, output: Int, cacheCreation: Int, cacheRead: Int) -> Double {
        inputCost(input) + outputCost(output) + cacheCost(creation: cacheCreation, read: cacheRead)
    }

    func inputCost(_ tokens: Int) -> Double { Double(tokens) * input }
    func outputCost(_ tokens: Int) -> Double { Double(tokens) * output }
    func cacheCost(creation: Int, read: Int) -> Double {
        Double(creation) * cacheCreation + Double(read) * cacheRead
    }
}

/// Maps normalized model name → per-token rates. `normalize()` collapses aliases like `claude-3-opus-20240229` → `claude-3-opus`.
final class PricingEngine: Sendable {
    static let shared = PricingEngine()

    // OSAllocatedUnfairLock itself is Sendable when its State is Sendable, so
    // the class no longer needs @unchecked Sendable.
    private let state = OSAllocatedUnfairLock(initialState: [String: ModelPricing]())

    private init() {
        state.withLock { $0 = Self.loadInitial() }
    }

    // Collapses variant strings (prefix/-YYYYMMDD/-latest) to one pricing key.
    // Idempotent — CacheStore+Writes pre-normalizes too, which is safe.
    static func normalize(_ model: String) -> String {
        var name = model.lowercased()
        if let slash = name.lastIndex(of: "/") {
            name = String(name[name.index(after: slash)...])
        }
        name = name.replacingOccurrences(of: "-\\d{8}$", with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "-latest$", with: "", options: .regularExpression)
        return name
    }

    func pricing(for model: String) -> ModelPricing? {
        state.withLock { $0[Self.normalize(model)] }
    }

    func cost(input: Int, output: Int, cacheCreation: Int, cacheRead: Int, model: String) -> Double {
        guard let p = pricing(for: model) else { return 0 }
        return p.cost(input: input, output: output, cacheCreation: cacheCreation, cacheRead: cacheRead)
    }

    // Snapshot for batch cost computation: callers that already hold
    // pre-normalized model strings (e.g. `normalized_model` from the DB) can
    // skip the per-row lock acquire + normalize.
    internal func snapshot() -> [String: ModelPricing] {
        state.withLock { $0 }
    }

    // Swap the in-memory table. Keys are normalized so the invariant "every
    // key in `state` is normalized" holds regardless of source (syncer-saved,
    // hand-edited App Support file, or bundled).
    func reload(_ table: [String: ModelPricing]) {
        let normalized = Self.normalizeTable(table)
        state.withLock { $0 = normalized }
    }

    // True if `reload(table)` would leave state unchanged. Normalizes inside
    // so callers can pass raw (pre-normalized) tables; single lock acquire.
    internal func matches(_ table: [String: ModelPricing]) -> Bool {
        state.withLock { $0 == Self.normalizeTable(table) }
    }

    private static func loadInitial() -> [String: ModelPricing] {
        normalizeTable(PricingStore.shared.load() ?? loadBundled())
    }

    // Internal so tests can restore the process-global PricingEngine.shared
    // after mutating it via reload(_:).
    internal static func loadBundled() -> [String: ModelPricing] {
        let url = Bundle.module.url(forResource: "Pricing", withExtension: "json")
            ?? Bundle.main.url(forResource: "Pricing", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: ModelPricing].self, from: data)
        else { return [:] }
        return entries
    }

    private static func normalizeTable(_ raw: [String: ModelPricing]) -> [String: ModelPricing] {
        var result = [String: ModelPricing]()
        for (k, v) in raw { result[normalize(k)] = v }
        return result
    }
}
