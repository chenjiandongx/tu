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
        HStack(spacing: 2) {
            Image(systemName: "square.grid.2x2.fill")
            Circle()
                .fill(.green)
                .frame(width: 6, height: 6)
                .opacity(monitor.isActive ? 1 : 0)
        }
        .animation(.easeInOut, value: monitor.isActive)
        .task { monitor.startPolling() }
    }
}
