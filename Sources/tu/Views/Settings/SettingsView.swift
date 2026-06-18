import SwiftUI

struct SettingsView: View {
    @Environment(WallViewModel.self) private var vm

    // Persists the last-selected category across launches per window.
    @SceneStorage("settings.selectedCategory")
    private var selectedCategory: SettingsCategory.ID = SettingsCategory.general.id

    var body: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selectedCategory) { category in
                sidebarRow(category)
                    .tag(category.id)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            switch SettingsCategory(rawValue: selectedCategory) ?? .general {
            case .about: AboutSettings()
            case .general: GeneralSettings()
            case .pricing: PricingSettings()
            }
        }
        .frame(width: 640, height: 420)
        .frame(minWidth: 540, minHeight: 360)
    }

    @ViewBuilder
    private func sidebarRow(_ category: SettingsCategory) -> some View {
        switch category {
        case .pricing:
            // Dot color telegraphs pricing health: red = last refresh failed,
            // yellow = never refreshed (still on bundled), clear otherwise.
            let color: Color = {
                if vm.pricingErrorMessage != nil { return .red }
                if vm.pricingUpdatedAt == nil { return .yellow }
                return .clear
            }()
            HStack(spacing: 6) {
                Label(category.title, systemImage: category.systemImage)
                Circle().fill(color).frame(width: 7, height: 7)
            }
        default:
            Label(category.title, systemImage: category.systemImage)
        }
    }
}
