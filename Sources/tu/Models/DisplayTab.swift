import Foundation

enum DisplayTab: String, CaseIterable, Identifiable {
    case token
    case project
    case model
    case quota

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .token: "Token"
        case .project: "Project"
        case .model: "Model"
        case .quota: "Quota"
        }
    }
}
