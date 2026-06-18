import AppKit

@MainActor
enum ReceiptExporter {
    static func renderPNG(receipt: UsageReceipt) -> Data? {
        let text = ReceiptText.render(receipt)
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let attr = NSAttributedString(string: text, attributes: attrs)

        // Measure unconstrained — receipt is a fixed-width block of text, no wrapping.
        let maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let measureBounds = attr.boundingRect(
            with: maxSize,
            options: [.usesLineFragmentOrigin, .usesDeviceMetrics]
        )
        let textWidth = ceil(measureBounds.width)
        let textHeight = ceil(measureBounds.height)

        let padding: CGFloat = 16
        let imageWidth = textWidth + 2 * padding
        let imageHeight = textHeight + 2 * padding

        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(imageWidth * scale),
            pixelsHigh: Int(imageHeight * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: imageWidth, height: imageHeight)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx

        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: imageWidth, height: imageHeight)).fill()

        attr.draw(in: NSRect(x: padding, y: padding, width: textWidth, height: textHeight))

        return rep.representation(using: .png, properties: [:])
    }

    static func savePNG(receipt: UsageReceipt) {
        guard let png = renderPNG(receipt: receipt) else {
            presentFailure(ReceiptExportError.renderFailed)
            return
        }
        // LSUIElement apps don't auto-activate; without this the panel can
        // surface behind whatever was frontmost.
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = defaultFilename()
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url)
        } catch {
            presentFailure(error)
        }
    }

    static func copyPNG(receipt: UsageReceipt) {
        guard let png = renderPNG(receipt: receipt),
              let nsImage = NSImage(data: png) else {
            presentFailure(ReceiptExportError.renderFailed)
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([nsImage])
    }

    private static func presentFailure(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Could not export receipt"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private static func defaultFilename() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "tu-receipt-\(f.string(from: Date.now)).png"
    }
}

enum ReceiptExportError: LocalizedError {
    case renderFailed
    var errorDescription: String? {
        switch self {
        case .renderFailed: return "Failed to render the receipt image."
        }
    }
}
