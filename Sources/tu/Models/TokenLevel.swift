import Foundation

// Glyph weights are powers of 4 so each tier composes cleanly into the next:
// 👑=64, ☀️=16, 🌙=4, ⭐=1. Display order is large-to-small.
struct TokenLevel: Equatable {
    static let tokensPerLevel = 100_000_000  // 1亿

    let totalTokens: Int
    let level: Int
    let crowns: Int
    let suns: Int
    let moons: Int
    let stars: Int
    let tokensToNextLevel: Int

    init(totalTokens: Int) {
        // Clamp negative inputs to 0 — defensive; parser shouldn't produce them.
        let safe = max(0, totalTokens)
        self.totalTokens = safe
        // safe ≥ 0 ⇒ safe/100M ≥ 0 ⇒ +1 ≥ 1, so level is always ≥ 1.
        // < 100M tokens = level 1 (no zero level per spec).
        self.level = safe / Self.tokensPerLevel + 1
        self.crowns = level / 64
        let r1 = level % 64
        self.suns = r1 / 16
        let r2 = r1 % 16
        self.moons = r2 / 4
        self.stars = r2 % 4
        // Current level covers [(level-1)*100M, level*100M); next threshold is the
        // upper bound. tokensToNext = upper - current.
        self.tokensToNextLevel = level * Self.tokensPerLevel - safe
    }
}
