import SwiftUI

struct ReceiptCardView: View {
    let theme: ReceiptTheme
    let receipt: UsageReceipt
    let username: String

    var body: some View {
        switch theme {
        case .classic:
            ClassicCard(receipt: receipt, username: username)
        case .thermal:
            ThermalCard(receipt: receipt, username: username)
        case .trattoria:
            TrattoriaCard(receipt: receipt, username: username)
        case .ledger:
            LedgerCard(receipt: receipt, username: username)
        case .cyber:
            CyberCard(receipt: receipt, username: username)
        case .telegram:
            TelegramCard(receipt: receipt, username: username)
        }
    }
}
