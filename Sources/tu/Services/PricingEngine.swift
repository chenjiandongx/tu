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
    private struct State {
        var catalog: [String: ModelPricing] = [:]
        var prices: [String: ModelPricing] = [:]
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    // Bare-name → pricing-key aliases (Kimi's endpoint logs `k3`; OpenRouter
    // keys normalize to `kimi-k3`). Bundled defaults merged with the App
    // Support override (per-key, override wins), so hand-adding one alias
    // never drops the built-ins.
    private let aliases: [String: String]
    private let variants: [PricingVariant]
    private let fallback: [String: ModelPricing]

    convenience init(store: PricingStore = .shared) {
        let aliases = Self.loadBundledAliases().merging(store.loadAliases() ?? [:]) { _, new in new }
        self.init(table: store.load() ?? [:], aliases: aliases, fallback: Self.loadBundled())
    }

    init(
        table: [String: ModelPricing], aliases: [String: String] = [:],
        variants: [PricingVariant] = PricingEngine.loadBundledVariants(), fallback: [String: ModelPricing] = [:]
    ) {
        self.aliases = aliases
        self.variants = variants
        self.fallback = fallback
        state.withLock {
            $0 = State(catalog: table, prices: Self.normalizeTable(Self.overlay(table, on: fallback), aliases: aliases, variants: variants))
        }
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
        state.withLock { Self.lookup(model, in: $0.prices) }
    }

    func cost(input: Int, output: Int, cacheCreation: Int, cacheRead: Int, model: String) -> Double {
        guard let p = pricing(for: model) else { return 0 }
        return p.cost(input: input, output: output, cacheCreation: cacheCreation, cacheRead: cacheRead)
    }

    // Batch readers resolve raw identities against one immutable rate snapshot
    // without taking the engine lock for each grouped row.
    internal func snapshot() -> [String: ModelPricing] {
        state.withLock { $0.prices }
    }

    // Restoring resolved snapshots would promote generated aliases into catalog
    // entries and let repeated reloads chain automatic derivations.
    internal func catalogSnapshot() -> [String: ModelPricing] {
        state.withLock { $0.catalog }
    }

    internal static func lookup(_ model: String, in prices: [String: ModelPricing]) -> ModelPricing? {
        prices[model.lowercased()] ?? prices[normalize(model)]
    }

    // Build exact and derived lookups together before atomically replacing state.
    func reload(_ table: [String: ModelPricing]) {
        let normalized = Self.normalizeTable(Self.overlay(table, on: fallback), aliases: aliases, variants: variants)
        state.withLock { $0 = State(catalog: table, prices: normalized) }
    }

    // True if `reload(table)` would leave state unchanged. Normalizes inside
    // so callers can pass raw (pre-normalized) tables; single lock acquire.
    internal func matches(_ table: [String: ModelPricing]) -> Bool {
        state.withLock { $0.prices == Self.normalizeTable(Self.overlay(table, on: fallback), aliases: aliases, variants: variants) }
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

    // Saved catalogs can use legacy bare keys while refreshed catalogs use
    // qualified IDs. A local identity replaces its bundled normalized group so
    // a stale bare fallback cannot override fresh qualified rates or ambiguity.
    private static func overlay(_ table: [String: ModelPricing], on fallback: [String: ModelPricing]) -> [String: ModelPricing] {
        let localNames = Set(table.keys.map(normalize))
        return fallback.filter { !localNames.contains(normalize($0.key)) }.merging(table) { _, local in local }
    }

    // Exact catalog identities win. Automatic names require agreement on all
    // rates; dictionary order must never decide which price a collision uses.
    private static func normalizeTable(
        _ raw: [String: ModelPricing], aliases: [String: String], variants: [PricingVariant]
    ) -> [String: ModelPricing] {
        let exact = canonicalCatalog(raw.map { ($0.key, $0.value) })
        let normalizedInputs = raw.map { (normalize($0.key), $0.value) }
        let normalized = agreedPrices(normalizedInputs)
        var blocked = Set(normalizedInputs.map { $0.0 }).subtracting(normalized.keys)
        let catalog = exact.merging(normalized) { exact, _ in exact }
        var result = catalog
        var candidates: [(String, ModelPricing)] = []
        for (alias, target) in aliases {
            guard let rate = lookup(target, in: catalog) else { continue }
            candidates.append((alias.lowercased(), rate))
            candidates.append((normalize(alias), rate))
        }
        let aliasPrices = agreedPrices(candidates)
        blocked.formUnion(Set(candidates.map { $0.0 }).subtracting(aliasPrices.keys))
        result.merge(aliasPrices) { existing, _ in existing }

        candidates = []
        for rule in variants where !rule.prefix.isEmpty {
            for (base, rate) in normalized where base.hasPrefix(rule.prefix) && !base.contains(":") && !base.contains("/") {
                guard !rule.suffixes.contains(where: { base.hasSuffix("-" + $0) }) else { continue }
                for suffix in rule.suffixes where !suffix.isEmpty {
                    candidates.append((base + "-" + suffix, rate))
                }
            }
        }
        let familyPrices = agreedPrices(candidates)
        blocked.formUnion(Set(candidates.map { $0.0 }).subtracting(familyPrices.keys))
        result.merge(familyPrices.filter { !blocked.contains($0.key) }) { existing, _ in existing }

        // Only catalog keys seed prefix elision, never generated names or aliases.
        candidates = normalized.compactMap { key, rate in
            guard let index = key.firstIndex(of: "-") else { return nil }
            let suffix = String(key[key.index(after: index)...])
            return suffix.isEmpty ? nil : (suffix, rate)
        }
        result.merge(agreedPrices(candidates).filter { !blocked.contains($0.key) }) { existing, _ in existing }
        return result
    }

    internal static func canonicalCatalog(_ entries: [(String, ModelPricing)]) -> [String: ModelPricing] {
        agreedPrices(entries.map { ($0.0.lowercased(), $0.1) })
    }

    private static func agreedPrices(_ candidates: [(String, ModelPricing)]) -> [String: ModelPricing] {
        var result: [String: ModelPricing] = [:]
        var conflicts: Set<String> = []
        for (key, rate) in candidates where !key.isEmpty {
            if let existing = result[key], existing != rate { conflicts.insert(key) }
            result[key] = rate
        }
        for key in conflicts { result.removeValue(forKey: key) }
        return result
    }
}
