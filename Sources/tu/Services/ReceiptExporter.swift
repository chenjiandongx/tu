import AppKit
import SwiftUI

@MainActor
enum ReceiptExporter {
    static func renderPNG(receipt: UsageReceipt) -> Data? {
        let renderer = ImageRenderer(content: ReceiptView(receipt: receipt))
        renderer.scale = 2.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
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
