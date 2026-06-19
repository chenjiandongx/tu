import AppKit

@MainActor
enum ReceiptExporter {
    static func copy(receipt: UsageReceipt, username: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ReceiptText.render(receipt, username: username), forType: .string)
    }
}
