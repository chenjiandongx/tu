import AppKit
import SwiftUI

@MainActor
enum ReceiptImageRenderer {
    // 3.0 = retina @3x. Crisper for shared PNGs; file-size cost is acceptable
    // given the small canvas dimensions.
    static let scale: CGFloat = 3.0

    // Padding around the card so the drop shadow has room to bleed and
    // ImageRenderer captures it instead of clipping at the card edge.
    private static let shadowPadding: CGFloat = 60

    static func renderPNG(receipt: UsageReceipt, username: String, theme: ReceiptTheme) -> Data {
        let card = ReceiptCardView(theme: theme, receipt: receipt, username: username)
        // Shadow tuned to mimic macOS window screenshot: heavy bottom (y: 14),
        // soft blur (radius 32), low opacity so it reads as floating, not stamped.
        let shadowed = card
            .shadow(color: .black.opacity(0.22), radius: 32, x: 0, y: 14)
            .padding(shadowPadding)
        let renderer = ImageRenderer(content: shadowed)
        renderer.scale = scale
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return Data()
        }
        return png
    }
}
