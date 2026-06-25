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
            MenuBarLabel(
                monitor: monitor,
                quotaSeverity: MenuBarQuotaSeverity.resolve(from: viewModel.quotaByAgent)
            )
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
    let quotaSeverity: MenuBarQuotaSeverity

    var body: some View {
        Image(nsImage: MenuBarIconImage.image(isActive: monitor.isActive, quotaSeverity: quotaSeverity))
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            // Intentional: draw the status item as original-color NSImages.
            // MenuBarExtra has repeatedly failed to retint custom template
            // NSImages here, leaving the idle icon black on the dark menu bar.
            // Keep idle explicitly white and active explicitly green.
            .animation(.easeInOut(duration: 0.2), value: monitor.isActive)
            .animation(.easeInOut(duration: 0.2), value: quotaSeverity)
    }
}

enum MenuBarQuotaSeverity: Int, Comparable, Sendable {
    case normal
    case warning
    case critical

    static func resolve(from quotas: [QuotaAgent: SubscriptionQuota]) -> Self {
        quotas.values.reduce(.normal) { severity, quota in
            guard quota.success else { return severity }
            let quotaSeverity = quota.tiers.reduce(.normal) { tierSeverity, tier in
                max(tierSeverity, Self(utilization: tier.utilization))
            }
            return max(severity, quotaSeverity)
        }
    }

    private init(utilization: Double) {
        if utilization >= 90 {
            self = .critical
        } else if utilization >= 70 {
            self = .warning
        } else {
            self = .normal
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

private enum MenuBarIconImage {
    private static let idle = makeImage(baseColor: .white, severity: .normal)
    private static let active = makeImage(baseColor: .systemGreen, severity: .normal)
    private static let idleWarning = makeImage(baseColor: .white, severity: .warning)
    private static let idleCritical = makeImage(baseColor: .white, severity: .critical)
    private static let activeWarning = makeImage(baseColor: .systemGreen, severity: .warning)
    private static let activeCritical = makeImage(baseColor: .systemGreen, severity: .critical)

    static func image(isActive: Bool, quotaSeverity: MenuBarQuotaSeverity) -> NSImage {
        switch (isActive, quotaSeverity) {
        case (false, .normal): idle
        case (true, .normal): active
        case (false, .warning): idleWarning
        case (true, .warning): activeWarning
        case (false, .critical): idleCritical
        case (true, .critical): activeCritical
        }
    }

    private static func makeImage(baseColor: NSColor, severity: MenuBarQuotaSeverity) -> NSImage {
        let alertColor: NSColor? = switch severity {
        case .normal: nil
        case .warning: .systemOrange
        case .critical: .systemRed
        }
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
            (alertColor ?? baseColor).setStroke()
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
