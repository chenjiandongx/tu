import Testing
@testable import tu

struct PricingConfigurationTests {
    @Test func catalogHasValidRatesAndDistinctCanonicalKeys() throws {
        let catalog = PricingEngine.loadBundled()
        try #require(!catalog.isEmpty)
        let keys = catalog.keys.map { $0.lowercased() }
        #expect(Set(keys).count == catalog.count)
        for (model, price) in catalog {
            #expect(!PricingEngine.normalize(model).isEmpty)
            #expect(price.input.isFinite && price.input > 0, "Invalid input rate for \(model)")
            #expect(price.output.isFinite && price.output > 0, "Invalid output rate for \(model)")
            #expect(price.cacheCreation.isFinite && price.cacheCreation >= 0, "Invalid cache creation rate for \(model)")
            #expect(price.cacheRead.isFinite && price.cacheRead >= 0, "Invalid cache read rate for \(model)")
        }
    }

    @Test func everyBundledAliasHasADirectTargetAndResolvesInAllReaders() throws {
        let catalog = PricingEngine.loadBundled()
        let aliases = PricingEngine.loadBundledAliases()
        try #require(!aliases.isEmpty)
        let keys = aliases.keys.map { $0.lowercased() }
        #expect(Set(keys).count == aliases.count)
        let canonical = Dictionary(catalog.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        let engine = PricingEngine(table: catalog, aliases: aliases)
        let snapshot = engine.snapshot()
        for (alias, target) in aliases {
            let key = PricingEngine.normalize(alias)
            let targetKey = PricingEngine.normalize(target)
            #expect(!key.isEmpty && alias.lowercased() != target.lowercased(), "Invalid alias \(alias)")
            let candidates = catalog.filter { PricingEngine.normalize($0.key) == targetKey }.map(\.value)
            let agreed = candidates.first.flatMap { first in candidates.allSatisfy { $0 == first } ? first : nil }
            let targetRate = try #require(canonical[target.lowercased()] ?? agreed, "Missing or ambiguous target for \(alias): \(target)")
            let expected = canonical[alias.lowercased()] ?? targetRate
            #expect(engine.pricing(for: alias) == expected, "Lookup failed for \(alias)")
            #expect(snapshot[alias.lowercased()] == expected, "Snapshot failed for \(alias)")
        }
    }
    @Test func everyConfiguredFamilyAutomaticallyCoversFutureCatalogModels() throws {
        let variants = PricingEngine.loadBundledVariants()
        try #require(!variants.isEmpty)
        #expect(Set(variants.map(\.prefix)).count == variants.count)
        let rate = ModelPricing(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
        for rule in variants {
            #expect(!rule.prefix.isEmpty && rule.prefix == rule.prefix.lowercased())
            #expect(!rule.suffixes.isEmpty && Set(rule.suffixes).count == rule.suffixes.count)
            let base = rule.prefix + "future-fixture"
            let engine = PricingEngine(table: [base: rate], variants: [rule])
            for suffix in rule.suffixes {
                #expect(!suffix.isEmpty && suffix == suffix.lowercased() && !suffix.contains(":"))
                #expect(engine.pricing(for: base + "-" + suffix) == rate)
                #expect(engine.snapshot()[base + "-" + suffix] == rate)
            }
        }
    }
}
