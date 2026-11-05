import Foundation

enum DisplayTab: String, CaseIterable, Identifiable {
    case activity
    case project
    case model

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .activity: "Activity"
        case .project: "Project"
        case .model: "Model"
        }
    }
}
