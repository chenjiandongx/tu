import AppKit
import UniformTypeIdentifiers

@MainActor
enum ReceiptExporter {
    static func copy(receipt: UsageReceipt, username: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ReceiptText.render(receipt, username: username), forType: .string)
    }

    // Keyed off generatedAt so re-exports stay name-stable; TXN disambiguates
    // same-day receipts, theme disambiguates variants of the same receipt.
    // Pure formatter call — nonisolated so tests can call it without an actor hop.
    nonisolated static func defaultFilename(for receipt: UsageReceipt, theme: ReceiptTheme) -> String {
        let date = filenameFormatter.string(from: receipt.generatedAt)
        let txn = ReceiptText.txnID(from: receipt.generatedAt)
        return "tu-receipt-\(date)-\(txn)-\(theme.rawValue).png"
    }

    // Shows the save panel before rendering so cancel costs nothing and the
    // Save click isn't blocked by the PNG bake. Returns nil on cancel or
    // empty render; throws on disk-write failure.
    static func savePNG(
        receipt: UsageReceipt,
        username: String,
        theme: ReceiptTheme
    ) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Receipt Image"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = defaultFilename(for: receipt, theme: theme)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let data = ReceiptImageRenderer.renderPNG(receipt: receipt, username: username, theme: theme)
        guard !data.isEmpty else { return nil }
        try data.write(to: url, options: .atomic)
        return url
    }

    private nonisolated static let filenameFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "yyyyMMdd"
        return f
    }()
}
