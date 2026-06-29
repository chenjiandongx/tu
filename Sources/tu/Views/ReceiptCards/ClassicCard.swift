import SwiftUI

struct ClassicCard: View {
    let receipt: UsageReceipt
    let username: String

    var body: some View {
        let text = ReceiptText.render(receipt, username: username)
        ReceiptView(text: text)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }
}
