import Testing
@testable import tu

// All tests touching PricingEngine.shared (directly or indirectly via
// reload/cost) route through PricingTestSerializer so they don't race with
// each other across parallel Swift Testing suites.
@Suite(.serialized)
struct PricingEngineTests {
    @Test func testNormalizeStripsDateSuffix() {
        #expect(PricingEngine.normalize("claude-sonnet-4-20250514") == "claude-sonnet-4")
    }

    @Test func testNormalizeStripsProviderPrefix() {
        #expect(PricingEngine.normalize("anthropic/claude-sonnet-4-20250514") == "claude-sonnet-4")
    }

    @Test func testNormalizeLowercases() {
        #expect(PricingEngine.normalize("GPT-4.1") == "gpt-4.1")
    }

    @Test func testNormalizeStripsLatest() {
        #expect(PricingEngine.normalize("claude-opus-4-latest") == "claude-opus-4")
    }

    @Test func testNormalizeUnknownModelPassthrough() {
        #expect(PricingEngine.normalize("deepseek-chat") == "deepseek-chat")
    }

    @Test func testNormalizeNoOp() {
        #expect(PricingEngine.normalize("claude-sonnet-4") == "claude-sonnet-4")
    }

    @Test func testKnownModelPricing() async {
        await withPricing(["test-sonnet": ModelPricing(input: 3e-6, output: 1.5e-5, cacheCreation: 0, cacheRead: 0)]) {
            let p = PricingEngine.shared.pricing(for: "test-sonnet")
            #expect(p != nil)
            #expect(p!.input == 3e-6)
            #expect(p!.output > p!.input)
        }
    }

    @Test func testUnknownModelReturnsNil() async {
        await withTestSerializer {
            let p = PricingEngine.shared.pricing(for: "totally-fake-model-xyz")
            #expect(p == nil)
        }
    }

    @Test func testCostCalculation() async {
        await withPricing(["test-sonnet": ModelPricing(input: 3e-6, output: 1.5e-5, cacheCreation: 0, cacheRead: 0)]) {
            let cost = PricingEngine.shared.cost(
                input: 1_000_000, output: 1_000_000,
                cacheCreation: 0, cacheRead: 0,
                model: "test-sonnet"
            )
            #expect(abs(cost - 18.0) < 0.0001)
        }
    }

    @Test func testCostUnknownModel() async {
        await withTestSerializer {
            let cost = PricingEngine.shared.cost(
                input: 1_000_000, output: 1_000_000,
                cacheCreation: 0, cacheRead: 0,
                model: "totally-fake-model-xyz"
            )
            #expect(cost == 0)
        }
    }

    @Test func testReloadSwapsTableUnderLock() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            engine.reload(["prior-model": ModelPricing(input: 3, output: 15, cacheCreation: 0, cacheRead: 0)])
            engine.reload(["totally-fake-model-xyz": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)])
            #expect(engine.pricing(for: "totally-fake-model-xyz")?.input == 1)
            // Reload fully replaces; prior keys no longer resolve.
            #expect(engine.pricing(for: "prior-model") == nil)
        }
    }

    @Test func testReloadNormalizesKeys() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            engine.reload(["anthropic/claude-haiku-4-latest": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)])
            #expect(engine.pricing(for: "Claude-Haiku-4-20251001")?.input == 1)
        }
    }

    @Test func testMatchesReturnsTrueForIdenticalTable() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let table = ["claude-sonnet-4": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)]
            engine.reload(table)
            #expect(engine.matches(table))
        }
    }

    @Test func testMatchesReturnsFalseForDifferentTable() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            engine.reload(["claude-sonnet-4": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)])
            let different = ["claude-sonnet-4": ModelPricing(input: 3, output: 4, cacheCreation: 0, cacheRead: 0)]
            #expect(!engine.matches(different))
        }
    }

    @Test func testMatchesNormalizesKeysBeforeComparing() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            // Non-normalized keys that collapse to the same normalized form.
            let normalized = ["claude-haiku-4": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)]
            engine.reload(normalized)
            let preNormalized = ["anthropic/claude-haiku-4-latest": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)]
            #expect(engine.matches(preNormalized))
        }
    }

    @Test func testDerivedSuffixResolvesBareNameToVendorKey() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let kimi = ModelPricing(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
            engine.reload(["moonshotai/kimi-k3": kimi])
            #expect(engine.pricing(for: "k3") == kimi)
            // Batch cost readers (CacheStore+Costs) hit snapshot() directly.
            #expect(engine.snapshot()["k3"] == kimi)
        }
    }

    @Test func testDerivedSuffixResolvesMultiSegmentBareName() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let pro = ModelPricing(input: 2, output: 10, cacheCreation: 0, cacheRead: 0)
            engine.reload(["kimi-k3.1-pro": pro, "claude-sonnet-4": ModelPricing(input: 1, output: 1, cacheCreation: 0, cacheRead: 0)])
            #expect(engine.pricing(for: "k3.1-pro") == pro)
        }
    }

    @Test func testBundledPricingLoadsValidCatalog() async {
        await withTestSerializer {
            let bundled = PricingEngine.loadBundled()
            #expect(!bundled.isEmpty)
            for (model, rates) in bundled {
                #expect(rates.input > 0, "non-positive input rate for \(model)")
                #expect(rates.output > 0, "non-positive output rate for \(model)")
                #expect(rates.cacheCreation >= 0, "negative cacheCreation rate for \(model)")
                #expect(rates.cacheRead >= 0, "negative cacheRead rate for \(model)")
            }
        }
    }

    @Test func testDerivedSuffixAmbiguousStaysUnpriced() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let a = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            let b = ModelPricing(input: 3, output: 4, cacheCreation: 0, cacheRead: 0)
            engine.reload(["kimi-k3": a, "other-k3": b])
            #expect(engine.pricing(for: "k3") == nil)
        }
    }

    @Test func testDerivedSuffixYieldsToRealEntry() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let kimi = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            let real = ModelPricing(input: 9, output: 9, cacheCreation: 9, cacheRead: 9)
            engine.reload(["kimi-k3": kimi, "k3": real])
            #expect(engine.pricing(for: "k3") == real)
        }
    }

    @Test func testExplicitAliasBeatsDerivedSuffix() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let aliased = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            let derived = ModelPricing(input: 9, output: 9, cacheCreation: 0, cacheRead: 0)
            engine.reload(["kimi-k2.5": aliased, "vendor-k2p5": derived])
            #expect(engine.pricing(for: "k2p5") == aliased)
        }
    }

    @Test func testAliasK2p5ResolvesToKimiK25() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let kimi = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            engine.reload(["kimi-k2.5": kimi])
            #expect(engine.pricing(for: "k2p5") == kimi)
        }
    }

    @Test func testAliasDeepSeekFlashResolvesToV4Flash() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            // dsh logs the bare account-tier name; pricing ships versioned keys.
            let flash = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            engine.reload(["deepseek-v4-flash": flash])
            #expect(engine.pricing(for: "deepseek-flash") == flash)
        }
    }

    @Test func testAliasAbsentWhenTargetMissing() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            engine.reload(["claude-sonnet-4": ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)])
            #expect(engine.pricing(for: "k3") == nil)
        }
    }

    @Test(arguments: ["low", "medium", "high", "xhigh"])
    func testGeminiNeonEffortAliasUsesCatalogRates(effort: String) async {
        await withPricing(["gemini-4-neon": ModelPricing(input: 3e-6, output: 15e-6, cacheCreation: 0, cacheRead: 0.15e-6)]) {
            let engine = PricingEngine.shared
            let base = engine.pricing(for: "gemini-4-neon")
            let variant = "gemini-4-neon-\(effort)"
            #expect(engine.pricing(for: variant) == base)
            #expect(engine.pricing(for: "google/\(variant.uppercased())") == base)
            #expect(engine.snapshot()[variant] == base)
            #expect(PricingEngine.normalize(variant) == variant)
            #expect(engine.pricing(for: "gemini-4-neon-unknown") == nil)
        }
    }

    @Test func testGeminiNeonAliasRequiresTargetAndYieldsToCatalogVariant() async {
        await withPricing([:]) {
            let engine = PricingEngine.shared
            #expect(engine.pricing(for: "gemini-4-neon-high") == nil)
            let base = ModelPricing(input: 1, output: 2, cacheCreation: 0, cacheRead: 0)
            let variant = ModelPricing(input: 3, output: 4, cacheCreation: 0, cacheRead: 0)
            engine.reload(["gemini-4-neon": base, "gemini-4-neon-high": variant])
            #expect(engine.pricing(for: "gemini-4-neon-high") == variant)
            engine.reload(["gemini-4-neon": base])
            #expect(engine.pricing(for: "gemini-4-neon-high") == base)
        }
    }

    @Test func testConcurrentReadsAreSafe() async {
        await withTestSerializer {
            let engine = PricingEngine.shared
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<200 {
                    group.addTask {
                        _ = engine.pricing(for: "claude-sonnet-4")
                    }
                }
            }
        }
    }

    @Test func testFormatCostZero() {
        #expect(WallColors.formatCost(0) == "$0.00")
    }

    @Test func testFormatCostSmall() {
        #expect(WallColors.formatCost(0.005) == "$0.01")
    }

    @Test func testFormatCostMedium() {
        #expect(WallColors.formatCost(12.50) == "$12.50")
    }

    @Test func testFormatCostLarge() {
        #expect(WallColors.formatCost(1234.56) == "$1234.56")
    }
}
