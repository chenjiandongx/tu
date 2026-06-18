import SwiftUI

struct ReceiptView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .textSelection(.enabled)
            .padding(.horizontal, 12)
            .padding(.bottom, ReceiptLayout.textBottomPadding)
    }
}
