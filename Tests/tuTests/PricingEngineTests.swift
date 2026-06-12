import Testing
@testable import tu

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

@Test func testKnownModelPricing() {
    let p = PricingEngine.shared.pricing(for: "claude-sonnet-4")
    #expect(p != nil)
    #expect(p!.input > 0)
    #expect(p!.output > p!.input)
}

@Test func testUnknownModelReturnsNil() {
    let p = PricingEngine.shared.pricing(for: "totally-fake-model-xyz")
    #expect(p == nil)
}

@Test func testCostCalculation() {
    let cost = PricingEngine.shared.cost(
        input: 1_000_000, output: 1_000_000,
        cacheCreation: 0, cacheRead: 0,
        model: "claude-sonnet-4"
    )
    #expect(cost > 0)
    let p = PricingEngine.shared.pricing(for: "claude-sonnet-4")!
    let expected = 1_000_000.0 * (p.input + p.output)
    #expect(abs(cost - expected) < 0.0001)
}

@Test func testCostUnknownModel() {
    let cost = PricingEngine.shared.cost(
        input: 1_000_000, output: 1_000_000,
        cacheCreation: 0, cacheRead: 0,
        model: "totally-fake-model-xyz"
    )
    #expect(cost == 0)
}

@Test func testAliasPricing() {
    let alias = PricingEngine.shared.pricing(for: "claude-3-5-sonnet")
    let canonical = PricingEngine.shared.pricing(for: "claude-sonnet-4")
    #expect(alias != nil)
    #expect(canonical != nil)
    #expect(alias!.input == canonical!.input)
    #expect(alias!.output == canonical!.output)
}

@Test func testFormatCostZero() {
    #expect(WallColors.formatCost(0) == "$0.00")
}

@Test func testFormatCostSmall() {
    #expect(WallColors.formatCost(0.005) == "$0.0050")
}

@Test func testFormatCostMedium() {
    #expect(WallColors.formatCost(12.50) == "$12.50")
}

@Test func testFormatCostLarge() {
    #expect(WallColors.formatCost(1234.56) == "$1234.56")
}
