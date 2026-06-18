import SwiftUI

struct SettingsView: View {
    // Persists the last-selected category across launches per window.
    @SceneStorage("settings.selectedCategory")
    private var selectedCategory: SettingsCategory.ID = SettingsCategory.general.id

    var body: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selectedCategory) { category in
                Label(category.title, systemImage: category.systemImage)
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
}
