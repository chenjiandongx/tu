import SwiftUI

// Gamified level card: emoji glyphs (large→small) plus a caption tracking
// progress to the next level. Hidden when there is no token data so the popover
// doesn't show a Level 1 badge for an empty cache.
struct LevelBadgeView: View {
    let totalTokens: Int

    var body: some View {
        if totalTokens > 0 {
            badgeBody
        }
    }

    // Extracted into a computed property so `TokenLevel` is only built when we
    // actually render, and `body` can early-return without `AnyView` (which
    // would defeat SwiftUI's view diffing).
    private var badgeBody: some View {
        let lvl = TokenLevel(totalTokens: totalTokens)
        return HStack(spacing: 10) {
            glyphRow(lvl)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 1) {
                Text("Lv. \(lvl.level)")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(WallColors.formatCount(lvl.tokensToNextLevel)) tokens to Lv. \(lvl.level + 1)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    // ForEach over indices, not `Array(repeating:)`. Identical strings under
    // `id: \.self` would collide and confuse SwiftUI diffing; indices are
    // unique per tier. Zero-count tiers contribute no elements (skipped).
    private func glyphRow(_ lvl: TokenLevel) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<lvl.crowns, id: \.self) { _ in Text("👑") }
            ForEach(0..<lvl.suns, id: \.self) { _ in Text("☀️") }
            ForEach(0..<lvl.moons, id: \.self) { _ in Text("🌙") }
            ForEach(0..<lvl.stars, id: \.self) { _ in Text("⭐") }
        }
    }
}
