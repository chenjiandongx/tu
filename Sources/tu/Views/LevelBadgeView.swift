import SwiftUI

// Gamified level card: emoji glyphs (large→small) plus a tokens-to-next caption.
struct LevelBadgeView: View {
    let totalTokens: Int

    var body: some View {
        if totalTokens > 0 {
            badgeBody
        }
    }

    private var badgeBody: some View {
        let lvl = TokenLevel(totalTokens: totalTokens)
        return HStack(spacing: 8) {
            glyphRow(lvl)
                .font(.system(size: 13))
            Text("Lv.\(lvl.level)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("\(WallColors.formatCount(lvl.tokensToNextLevel)) tokens to Lv.\(lvl.level + 1)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    // ForEach over indices — identical glyph strings under `id: \.self` would collide.
    private func glyphRow(_ lvl: TokenLevel) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<lvl.crowns, id: \.self) { _ in Text("👑") }
            ForEach(0..<lvl.suns, id: \.self) { _ in Text("☀️") }
            ForEach(0..<lvl.moons, id: \.self) { _ in Text("🌙") }
            ForEach(0..<lvl.stars, id: \.self) { _ in Text("⭐") }
        }
    }
}
