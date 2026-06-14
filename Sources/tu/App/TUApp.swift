import SwiftUI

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
