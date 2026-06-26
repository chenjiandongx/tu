import Testing
@testable import tu

private struct Case {
    let tokens: Int
    let level: Int
    let crowns: Int
    let suns: Int
    let moons: Int
    let stars: Int
    let tokensToNext: Int
}

private let cases: [Case] = [
    // Floor boundary: any value < 100M is level 1.
    Case(tokens: 0, level: 1, crowns: 0, suns: 0, moons: 0, stars: 1, tokensToNext: 100_000_000),
    Case(tokens: 99_999_999, level: 1, crowns: 0, suns: 0, moons: 0, stars: 1, tokensToNext: 1),
    // Tier crossings.
    Case(tokens: 100_000_000, level: 2, crowns: 0, suns: 0, moons: 0, stars: 2, tokensToNext: 100_000_000),
    Case(tokens: 400_000_000, level: 5, crowns: 0, suns: 0, moons: 1, stars: 1, tokensToNext: 100_000_000),
    // User-supplied examples (specs: 17 = ☀️⭐, 20 = ☀️🌙).
    Case(tokens: 1_600_000_000, level: 17, crowns: 0, suns: 1, moons: 0, stars: 1, tokensToNext: 100_000_000),
    Case(tokens: 1_700_000_000, level: 18, crowns: 0, suns: 1, moons: 0, stars: 2, tokensToNext: 100_000_000),
    Case(tokens: 1_900_000_000, level: 20, crowns: 0, suns: 1, moons: 1, stars: 0, tokensToNext: 100_000_000),
    // Crown boundary: 64 levels = 1 crown, decomposes cleanly.
    Case(tokens: 6_400_000_000, level: 65, crowns: 1, suns: 0, moons: 0, stars: 1, tokensToNext: 100_000_000),
    // Mid-level remainder (not a clean multiple of 100M).
    Case(tokens: 1_650_000_000, level: 17, crowns: 0, suns: 1, moons: 0, stars: 1, tokensToNext: 50_000_000),
    // Defensive: negative tokens clamp to 0 → level 1.
    Case(tokens: -1_000_000, level: 1, crowns: 0, suns: 0, moons: 0, stars: 1, tokensToNext: 100_000_000)
]

@Test
func testTokenLevelDecomposition() {
    for c in cases {
        let lvl = TokenLevel(totalTokens: c.tokens)
        #expect(lvl.level == c.level, "tokens=\(c.tokens) level")
        #expect(lvl.crowns == c.crowns, "tokens=\(c.tokens) crowns")
        #expect(lvl.suns == c.suns, "tokens=\(c.tokens) suns")
        #expect(lvl.moons == c.moons, "tokens=\(c.tokens) moons")
        #expect(lvl.stars == c.stars, "tokens=\(c.tokens) stars")
        #expect(lvl.tokensToNextLevel == c.tokensToNext, "tokens=\(c.tokens) tokensToNext")
        #expect(lvl.totalTokens == max(0, c.tokens), "tokens=\(c.tokens) totalTokens clamp")
    }
}

@Test
func testTokenLevelDecomposesGlyphCountsForUserExamples() {
    // Directly asserts the user's worked examples so a math regression surfaces
    // with the spec's own vocabulary rather than via field-by-field inference.
    let seventeen = TokenLevel(totalTokens: 1_600_000_000)
    #expect(seventeen.suns == 1 && seventeen.stars == 1 && seventeen.moons == 0 && seventeen.crowns == 0)

    let twenty = TokenLevel(totalTokens: 1_900_000_000)
    #expect(twenty.suns == 1 && twenty.moons == 1 && twenty.stars == 0 && twenty.crowns == 0)
}
