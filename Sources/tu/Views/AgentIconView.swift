import AppKit
import SwiftUI

@MainActor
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
        guard let url = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Icons")
                ?? Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 14, height: 14)
        return image
    }
}

// Shared SVG-first / SF-Symbol-fallback render. Both call sites (quota row +
// day-detail breakdown) go through this so sizing and fallback behavior can't
// drift apart.
struct AgentIconImage: View {
    let image: NSImage?
    let sfFallback: String
    let size: CGFloat

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: sfFallback)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        }
    }
}
