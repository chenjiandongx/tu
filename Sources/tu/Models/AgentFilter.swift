import Foundation

enum AgentFilter: Equatable, Hashable, Sendable {
    case all
    case agent(Agent)

    var displayName: String {
        switch self {
        case .all: "All"
        case .agent(let a): a.displayName
        }
    }
}
