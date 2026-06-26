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
        // Floor semantics: level N covers [N*100M, (N+1)*100M), so 1.9B → level 19.
        // < 100M clamps to level 1 (no zero level per spec), which makes level 1
        // double-wide — accepted trade-off for the >= boundary convention.
        let rawLevel = totalTokens / Self.tokensPerLevel
        self.level = max(1, rawLevel)
        self.crowns = level / 64
        let r1 = level % 64
        self.suns = r1 / 16
        let r2 = r1 % 16
        self.moons = r2 / 4
        self.stars = r2 % 4
        // Use rawLevel (not the clamped level) so the level-1 clamp doesn't push
        // the next threshold to 200M for tokens in [0, 100M).
        self.tokensToNextLevel = (rawLevel + 1) * Self.tokensPerLevel - totalTokens
    }
}
