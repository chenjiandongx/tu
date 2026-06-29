import SwiftUI

// Subtle "made with tu" attribution so shared receipt PNGs trace back to the
// app without dominating the card. Caller passes the card's ink color so the
// watermark inherits the visual palette instead of imposing its own.
struct ReceiptWatermark: View {
    let color: Color

    var body: some View {
        Text("made with tu")
            .font(.system(size: 8, design: .monospaced))
            .tracking(0.3)
            .foregroundStyle(color.opacity(0.45))
    }
}
