import SwiftUI

enum SettingsWindow {
    static let id = "settings"
}

@main
struct TUApp: App {
    @State private var viewModel = WallViewModel()
    @State private var monitor = AgentActivityMonitor()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(viewModel)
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
        }
        .windowResizability(.contentSize)
    }
}

private struct MenuBarLabel: View {
    let monitor: AgentActivityMonitor

    var body: some View {
        Image(systemName: "square.grid.2x2.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(monitor.isActive ? .green : .primary)
            .animation(.easeInOut, value: monitor.isActive)
    }
}
