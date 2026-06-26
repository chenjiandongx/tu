import Foundation

// Glyph weights are powers of 4 so each tier composes cleanly into the next:
// 👑=64, ☀️=16, 🌙=4, ⭐=1.
struct TokenLevel: Equatable {
    static let tokensPerLevel = 100_000_000

    let level: Int
    let crowns: Int
    let suns: Int
    let moons: Int
    let stars: Int
    let tokensToNextLevel: Int

    init(totalTokens: Int) {
        // < 100M tokens = level 1 (no zero level per spec).
        self.level = totalTokens / Self.tokensPerLevel + 1
        self.crowns = level / 64
        let r1 = level % 64
        self.suns = r1 / 16
        let r2 = r1 % 16
        self.moons = r2 / 4
        self.stars = r2 % 4
        self.tokensToNextLevel = level * Self.tokensPerLevel - totalTokens
    }
}
