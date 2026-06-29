import Foundation

enum ReceiptTheme: String, Identifiable, CaseIterable, Sendable {
    case classic
    case thermal
    case trattoria
    case ledger
    case cyber
    case telegram

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: "Classic"
        case .thermal: "Thermal"
        case .trattoria: "Trattoria"
        case .ledger: "Ledger"
        case .cyber: "Terminal"
        case .telegram: "Telegram"
        }
    }
}
