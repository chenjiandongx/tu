import SwiftUI

struct ReceiptView: View {
    let receipt: UsageReceipt

    var body: some View {
        Text(ReceiptText.render(receipt))
            .font(.system(size: 11, design: .monospaced))
            .textSelection(.enabled)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }
}
