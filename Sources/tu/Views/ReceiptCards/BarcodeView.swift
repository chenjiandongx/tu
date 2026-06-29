import SwiftUI

// Fake barcode purely for receipt aesthetics — does not encode real data.
// Deterministic per-seed so the same receipt re-renders identically.
struct BarcodeView: View {
    let seed: String
    var height: CGFloat = 36

    var body: some View {
        Canvas { context, size in
            var rng = SeededRNG(seed: seed)
            var x: CGFloat = 0
            while x < size.width {
                let barWidth = CGFloat.random(in: 1...4, using: &rng)
                let skip = CGFloat.random(in: 1...3, using: &rng)
                let rect = CGRect(x: x, y: 0, width: barWidth, height: size.height)
                context.fill(Path(rect), with: .color(.black))
                x += barWidth + skip
            }
        }
        .frame(height: height)
    }
}

// FNV-1a hash → xorshift64. Compact and stable across runs.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: String) {
        var hash: UInt64 = 14695981039346656037
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        state = hash == 0 ? 1 : hash
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
