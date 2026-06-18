import AppKit

@MainActor
enum ReceiptExporter {
    static func copy(receipt: UsageReceipt) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ReceiptText.render(receipt), forType: .string)
    }
}
