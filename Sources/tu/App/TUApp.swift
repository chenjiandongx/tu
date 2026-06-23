import AppKit
import SwiftUI

enum SettingsWindow {
    static let id = "settings"
}

@main
struct TUApp: App {
    @State private var viewModel = WallViewModel()
    @State private var settings = SettingsStore()
    @State private var monitor = AgentActivityMonitor()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(viewModel)
                .environment(settings)
        } label: {
            MenuBarLabel(monitor: monitor)
        }
        .menuBarExtraStyle(.window)

        // Independent window (not a popover sheet, which closes on focus loss).
        // `Window` (not `WindowGroup`) is single-instance — repeated clicks on
        // "Settings..." focus the existing window instead of spawning new ones.
        // LSUIElement apps have no main-menu bar, so this scene is the entry
        // point. Shares the viewModel with MenuBarExtra so both surfaces render
        // against one source of truth.
        Window("tu", id: SettingsWindow.id) {
            SettingsView()
                .environment(viewModel)
                .environment(settings)
        }
        .windowResizability(.contentSize)
    }
}

private struct MenuBarLabel: View {
    let monitor: AgentActivityMonitor

    var body: some View {
        Image(nsImage: MenuBarIconImage.image(isActive: monitor.isActive))
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            // Intentional: draw the status item as original-color NSImages.
            // MenuBarExtra has repeatedly failed to retint custom template
            // NSImages here, leaving the idle icon black on the dark menu bar.
            // Keep idle explicitly white and active explicitly green.
            .animation(.easeInOut(duration: 0.2), value: monitor.isActive)
    }
}

@MainActor
private enum MenuBarIconImage {
    private static let idle = makeImage(color: .white)
    private static let active = makeImage(color: .systemGreen)

    static func image(isActive: Bool) -> NSImage {
        isActive ? active : idle
    }

    private static func makeImage(color baseColor: NSColor) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        return NSImage(size: size, flipped: false) { _ in
            NSGraphicsContext.current?.imageInterpolation = .high

            let center = NSPoint(x: 9, y: 9)
            let radius: CGFloat = 8.25
            let rect = NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

            let track = NSBezierPath(ovalIn: rect)
            track.lineWidth = 1.05
            baseColor.withAlphaComponent(0.62).setStroke()
            track.stroke()

            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: 90,
                endAngle: -155,
                clockwise: true
            )
            arc.lineWidth = 1.15
            arc.lineCapStyle = .round
            baseColor.setStroke()
            arc.stroke()

            let tile: CGFloat = 3.6
            let gap: CGFloat = 1.55
            let gridSize = tile * 2 + gap
            let origin = NSPoint(x: (size.width - gridSize) / 2, y: (size.height - gridSize) / 2)
            baseColor.setFill()
            for row in 0..<2 {
                for col in 0..<2 {
                    let x = origin.x + CGFloat(col) * (tile + gap)
                    let y = origin.y + CGFloat(row) * (tile + gap)
                    let path = NSBezierPath(
                        roundedRect: NSRect(x: x, y: y, width: tile, height: tile),
                        xRadius: 1.1,
                        yRadius: 1.1
                    )
                    path.fill()
                }
            }

            return true
        }
    }
}
