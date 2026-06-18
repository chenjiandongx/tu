import SwiftUI

struct ReceiptView: View {
    let receipt: UsageReceipt

    var body: some View {
        Text(ReceiptText.render(receipt))
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }
}
