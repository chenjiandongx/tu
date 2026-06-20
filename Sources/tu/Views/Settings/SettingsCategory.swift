import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, agents, pricing, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .about: "About"
        case .agents: "Agents"
        case .general: "General"
        case .pricing: "Pricing"
        }
    }

    var systemImage: String {
        switch self {
        case .about: "info.circle"
        case .agents: "terminal"
        case .general: "gearshape"
        case .pricing: "dollarsign.circle"
        }
    }
}
