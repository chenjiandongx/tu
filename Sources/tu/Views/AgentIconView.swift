import AppKit

enum AgentIcon {
    static let images: [Agent: NSImage] = {
        var cache: [Agent: NSImage] = [:]
        for agent in Agent.allCases {
            if let img = loadSVG(name: agent.iconName) {
                cache[agent] = img
            }
        }
        return cache
    }()

    static let quotaImages: [QuotaAgent: NSImage] = {
        var cache: [QuotaAgent: NSImage] = [:]
        for agent in QuotaAgent.allCases {
            if let img = loadSVG(name: agent.iconName) {
                cache[agent] = img
            }
        }
        return cache
    }()

    private static func loadSVG(name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 14, height: 14)
        return image
    }
}
