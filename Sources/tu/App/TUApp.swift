import SwiftUI

@main
struct TUApp: App {
    @State private var viewModel = WallViewModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(viewModel)
        } label: {
            Image(systemName: "square.grid.2x2.fill")
        }
        .menuBarExtraStyle(.window)
    }
}
