import Foundation

enum DisplayTab: String, CaseIterable, Identifiable {
    case token
    case project
    case model

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .token: "Token"
        case .project: "Project"
        case .model: "Model"
        }
    }
}
