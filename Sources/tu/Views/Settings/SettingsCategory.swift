import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, pricing, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .about: "About"
        case .general: "General"
        case .pricing: "Pricing"
        }
    }

    var systemImage: String {
        switch self {
        case .about: "info.circle"
        case .general: "gearshape"
        case .pricing: "dollarsign.circle"
        }
    }
}
