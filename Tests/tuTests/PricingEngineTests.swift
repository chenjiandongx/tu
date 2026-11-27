import Testing
@testable import tu

private let ruleRates = ModelPricing(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
private let otherRates = ModelPricing(input: 5, output: 6, cacheCreation: 7, cacheRead: 8)

struct PricingEngineTests {
    @Test(arguments: [
        ("vendor/MODEL-20260101", "model"), ("vendor/MODEL-latest", "model"),
        ("model", "model"), ("unknown-variant", "unknown-variant")
    ])
    func normalizationIsIdempotent(input: String, expected: String) {
        #expect(PricingEngine.normalize(input) == expected)
        #expect(PricingEngine.normalize(PricingEngine.normalize(input)) == expected)
    }

    @Test func directAndSnapshotLookupAgree() {
        let engine = PricingEngine(table: ["vendor/MODEL-latest": ruleRates])
        #expect(engine.pricing(for: "MODEL-20260101") == ruleRates)
        #expect(engine.snapshot()["model"] == ruleRates)
        #expect(engine.pricing(for: "unknown") == nil)
        #expect(engine.cost(input: 1, output: 2, cacheCreation: 3, cacheRead: 4, model: "unknown") == 0)
    }

    @Test(arguments: [
        (0, 0, 0, 0, 0.0), (3, 0, 0, 0, 3.0), (0, 5, 0, 0, 10.0),
        (0, 0, 7, 0, 21.0), (0, 0, 0, 11, 44.0), (3, 5, 7, 11, 78.0)
    ])
    func tokenBucketsUseTheirOwnRates(input: Int, output: Int, creation: Int, read: Int, expected: Double) {
        let engine = PricingEngine(table: ["model": ruleRates])
        #expect(engine.cost(input: input, output: output, cacheCreation: creation, cacheRead: read, model: "model") == expected)
    }

    @Test func explicitAliasResolvesThroughLookupSnapshotAndReload() {
        let engine = PricingEngine(table: ["model": ruleRates], aliases: ["vendor/ALIAS-latest": "vendor/MODEL"])
        #expect(engine.pricing(for: "ALIAS") == ruleRates)
        #expect(engine.snapshot()["alias"] == ruleRates)
        #expect(engine.matches(["MODEL": ruleRates]))
        engine.reload(["model": otherRates])
        #expect(engine.pricing(for: "alias") == otherRates)
        #expect(engine.snapshot()["alias"] == otherRates)
        #expect(!engine.matches(["model": ruleRates]))
        engine.reload([:])
        #expect(engine.pricing(for: "alias") == nil)
        #expect(engine.snapshot().isEmpty)
    }

    @Test func directEntryBeatsAliasAndAliasBeatsDerivedSuffix() {
        let engine = PricingEngine(
            table: ["model": ruleRates, "vendor-alias": otherRates], aliases: ["alias": "model"]
        )
        #expect(engine.pricing(for: "alias") == ruleRates)
        engine.reload(["model": ruleRates, "vendor-alias": ruleRates, "alias": otherRates])
        #expect(engine.pricing(for: "alias") == otherRates)
        engine.reload(["unrelated": ruleRates])
        #expect(engine.pricing(for: "alias") == nil)
    }

    @Test(arguments: ["name", "multi-segment-name"])
    func uniqueDerivedSuffixUsesVendorRate(suffix: String) {
        let engine = PricingEngine(table: ["vendor-\(suffix)": ruleRates])
        #expect(engine.pricing(for: suffix) == ruleRates)
        #expect(engine.snapshot()[suffix] == ruleRates)
        engine.reload(["vendor-\(suffix)": ruleRates, "other-\(suffix)": otherRates])
        #expect(engine.pricing(for: suffix) == nil)
        engine.reload(["vendor-\(suffix)": ruleRates, suffix: otherRates])
        #expect(engine.pricing(for: suffix) == otherRates)
    }

    @Test(arguments: ["future-one", "future-two"])
    func configuredFamilyVariantsFollowCatalogBases(base: String) {
        let rule = PricingVariant(prefix: "family-", suffixes: ["low", "high"])
        let model = "family-" + base
        let engine = PricingEngine(table: [model: ruleRates], variants: [rule])
        for suffix in rule.suffixes {
            #expect(engine.pricing(for: model + "-" + suffix) == ruleRates)
            #expect(engine.snapshot()[model + "-" + suffix] == ruleRates)
        }
        #expect(engine.pricing(for: model + "-unknown") == nil)
        #expect(engine.pricing(for: "other-" + base + "-high") == nil)
        engine.reload([model: otherRates, model + "-high": ruleRates, model + ":batch": ruleRates])
        #expect(engine.pricing(for: model + "-high") == ruleRates)
        #expect(engine.pricing(for: model + "-low") == otherRates)
        #expect(engine.pricing(for: model + ":batch-high") == nil)
        #expect(engine.pricing(for: model + "-high-low") == nil)
        engine.reload([:])
        #expect(engine.pricing(for: model + "-high") == nil)
    }

    @Test func explicitAliasesOverrideGeneratedVariants() {
        let engine = PricingEngine(
            table: ["family-model": ruleRates, "override": otherRates],
            aliases: ["family-model-high": "override"],
            variants: [PricingVariant(prefix: "family-", suffixes: ["high"])]
        )
        #expect(engine.pricing(for: "family-model-high") == otherRates)
    }

    @Test func exactIdentitiesSurviveConflictingNormalizedCandidates() {
        let first = ["one/model-20260101": ruleRates, "two/model-20260102": otherRates]
        let second = ["two/model-20260102": otherRates, "one/model-20260101": ruleRates]
        let engine = PricingEngine(table: first)
        #expect(engine.pricing(for: "one/MODEL-20260101") == ruleRates)
        #expect(engine.pricing(for: "two/model-20260102") == otherRates)
        #expect(engine.pricing(for: "model") == nil)
        #expect(engine.matches(second))
        let original = engine.catalogSnapshot()
        engine.reload(original)
        #expect(engine.catalogSnapshot() == first)
        #expect(engine.pricing(for: "model") == nil)
        engine.reload(["one/model": ruleRates, "two/model": ruleRates])
        #expect(engine.pricing(for: "model") == ruleRates)
    }

    @Test func automaticNamesDoNotChainOrCrossPricingTiers() {
        let engine = PricingEngine(table: ["vendor-multi-name": ruleRates, "model:batch": ruleRates])
        #expect(engine.pricing(for: "multi-name") == ruleRates)
        #expect(engine.pricing(for: "name") == nil)
        #expect(engine.pricing(for: "model") == nil)
        #expect(engine.pricing(for: "model:batch") == ruleRates)
    }

    @Test func bundledFallbackFillsOnlyMissingModelGroupsAcrossReloads() {
        let fallback = ["model": ruleRates, "bundled-only": ruleRates]
        let engine = PricingEngine(table: ["vendor/model": otherRates], fallback: fallback)
        #expect(engine.pricing(for: "vendor/model") == otherRates)
        #expect(engine.pricing(for: "model") == otherRates)
        #expect(engine.pricing(for: "bundled-only") == ruleRates)
        #expect(engine.matches(["vendor/model": otherRates]))
        engine.reload(["one/model": ruleRates, "two/model": otherRates])
        #expect(engine.pricing(for: "model") == nil)
        #expect(engine.pricing(for: "bundled-only") == ruleRates)
        engine.reload([:])
        #expect(engine.pricing(for: "model") == ruleRates)
        #expect(engine.matches([:]))
    }

    @Test func automaticStagesCannotRefillAmbiguousNames() {
        let engine = PricingEngine(table: [
            "one/model": ruleRates, "two/model": otherRates, "vendor-model": ruleRates,
            "one/family-next-high": ruleRates, "two/family-next-high": otherRates,
            "family-next": ruleRates
        ], variants: [PricingVariant(prefix: "family-", suffixes: ["high"])])
        #expect(engine.pricing(for: "model") == nil)
        #expect(engine.pricing(for: "family-next-high") == nil)
        let explicit = PricingEngine(
            table: engine.catalogSnapshot(), aliases: ["model": "vendor-model"]
        )
        #expect(explicit.pricing(for: "model") == ruleRates)
    }

    @Test func instancesDoNotShareTablesOrAliases() {
        let first = PricingEngine(table: ["model": ruleRates], aliases: ["alias": "model"])
        let second = PricingEngine(table: ["model": otherRates])
        first.reload([:])
        #expect(second.pricing(for: "model") == otherRates)
        #expect(second.pricing(for: "alias") == nil)
    }

    @Test func concurrentReadsObserveCompleteTables() async {
        let engine = PricingEngine(table: ["model": ruleRates])
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<100 {
                group.addTask {
                    engine.reload(["model": index.isMultiple(of: 2) ? ruleRates : otherRates])
                    let rate = engine.pricing(for: "model")
                    #expect(rate == ruleRates || rate == otherRates)
                }
            }
        }
    }

    @Test(arguments: [(0.0, "$0.00"), (0.005, "$0.01"), (12.5, "$12.50"), (1234.56, "$1234.56")])
    func costFormatting(cost: Double, expected: String) {
        #expect(WallColors.formatCost(cost) == expected)
    }
}
