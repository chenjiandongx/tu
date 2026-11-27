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

struct PricingVariant: Codable, Sendable {
    let prefix: String
    let suffixes: [String]
}

/// Maps normalized model name → per-token rates. `normalize()` collapses aliases like `claude-3-opus-20240229` → `claude-3-opus`.
final class PricingEngine: Sendable {
    static let shared = PricingEngine()

    // OSAllocatedUnfairLock itself is Sendable when its State is Sendable, so
    // the class no longer needs @unchecked Sendable.
    private let state = OSAllocatedUnfairLock(initialState: [String: ModelPricing]())

    // Bare-name → pricing-key aliases (Kimi's endpoint logs `k3`; OpenRouter
    // keys normalize to `kimi-k3`). Bundled defaults merged with the App
    // Support override (per-key, override wins), so hand-adding one alias
    // never drops the built-ins.
    private let aliases: [String: String]
    private let variants: [PricingVariant]

    convenience init(store: PricingStore = .shared) {
        let aliases = Self.loadBundledAliases().merging(store.loadAliases() ?? [:]) { _, new in new }
        self.init(table: store.load() ?? Self.loadBundled(), aliases: aliases)
    }

    init(
        table: [String: ModelPricing], aliases: [String: String] = [:],
        variants: [PricingVariant] = PricingEngine.loadBundledVariants()
    ) {
        self.aliases = aliases
        self.variants = variants
        state.withLock { $0 = Self.normalizeTable(table, aliases: aliases, variants: variants) }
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
        let normalized = Self.normalizeTable(table, aliases: aliases, variants: variants)
        state.withLock { $0 = normalized }
    }

    // True if `reload(table)` would leave state unchanged. Normalizes inside
    // so callers can pass raw (pre-normalized) tables; single lock acquire.
    internal func matches(_ table: [String: ModelPricing]) -> Bool {
        state.withLock { $0 == Self.normalizeTable(table, aliases: aliases, variants: variants) }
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

    internal static func loadBundledAliases() -> [String: String] {
        let url = Bundle.module.url(forResource: "PricingAliases", withExtension: "json")
            ?? Bundle.main.url(forResource: "PricingAliases", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return entries
    }

    internal static func loadBundledVariants() -> [PricingVariant] {
        let url = Bundle.module.url(forResource: "PricingVariants", withExtension: "json")
            ?? Bundle.main.url(forResource: "PricingVariants", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([PricingVariant].self, from: data)
        else { return [] }
        return entries
    }

    // Inject after normalization so both snapshot() and pricing(for:) resolve
    // bare log names; alias keys and targets are normalized too, keeping
    // hand-edited alias files forgiving. A real table entry always wins over
    // an alias, and injection is symmetric on both sides of `matches`.
    private static func normalizeTable(
        _ raw: [String: ModelPricing], aliases: [String: String], variants: [PricingVariant]
    ) -> [String: ModelPricing] {
        var result = [String: ModelPricing]()
        for (k, v) in raw { result[normalize(k)] = v }
        let catalog = result
        for (alias, target) in aliases {
            let key = normalize(alias)
            guard result[key] == nil, let pricing = result[normalize(target)] else { continue }
            result[key] = pricing
        }
        for rule in variants where !rule.prefix.isEmpty {
            for (base, rate) in catalog where base.hasPrefix(rule.prefix) && !base.contains(":") && !base.contains("/") {
                guard !rule.suffixes.contains(where: { base.hasSuffix("-" + $0) }) else { continue }
                for suffix in rule.suffixes where !suffix.isEmpty {
                    let key = base + "-" + suffix
                    if result[key] == nil { result[key] = rate }
                }
            }
        }
        mergeDerivedSuffixes(into: &result)
        return result
    }

    // Some CLIs log bare names with the vendor prefix elided (Kimi logs
    // `k3.1-pro`; the catalog key is `kimi-k3.1-pro`). A first-hyphen suffix
    // of a catalog key inherits its pricing when exactly one key derives it,
    // so future model releases resolve without new mappings. Ambiguity stays
    // unpriced rather than risking a wrong match — money must never be wrong,
    // only visibly missing.
    private static func mergeDerivedSuffixes(into result: inout [String: ModelPricing]) {
        var counts = [String: Int]()
        for key in result.keys {
            guard let idx = key.firstIndex(of: "-") else { continue }
            let suffix = String(key[key.index(after: idx)...])
            guard !suffix.isEmpty else { continue }
            counts[suffix, default: 0] += 1
        }
        // Snapshot keys: the loop inserts entries, mutating iteration in place.
        for key in Array(result.keys) {
            guard let idx = key.firstIndex(of: "-") else { continue }
            let suffix = String(key[key.index(after: idx)...])
            guard counts[suffix] == 1, result[suffix] == nil else { continue }
            result[suffix] = result[key]
        }
    }
}
