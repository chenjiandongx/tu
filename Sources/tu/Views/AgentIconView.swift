import SwiftUI

struct AgentIconView: View {
    let agent: Agent
    let size: CGFloat

    var body: some View {
        if let nsImage = loadSVG(name: agent.iconName, size: size) {
            Image(nsImage: nsImage)
                .frame(width: size, height: size)
        } else {
            Image(systemName: agent.icon)
                .frame(width: size, height: size)
        }
    }
}

private func loadSVG(name: String, size: CGFloat) -> NSImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons") else {
        return nil
    }
    let image = NSImage(contentsOf: url)
    image?.size = NSSize(width: size, height: size)
    return image
}
