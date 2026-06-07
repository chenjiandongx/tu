import Foundation

enum DisplayTab: String, CaseIterable, Identifiable {
    case token
    case project

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .token: "Token"
        case .project: "Project"
        }
    }
}
