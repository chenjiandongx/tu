import SwiftUI

struct SettingsView: View {
    @Environment(WallViewModel.self) private var vm

    // Persists the last-selected category across launches per window.
    @SceneStorage("settings.selectedCategory")
    private var selectedCategory: SettingsCategory.ID = SettingsCategory.general.id

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            Divider()

            detail
        }
        .frame(width: 620, height: 420)
        .frame(minWidth: 580, minHeight: 380)
    }

    @ViewBuilder
    private var detail: some View {
        switch SettingsCategory(rawValue: selectedCategory) ?? .general {
        case .about: AboutSettings()
        case .agents: AgentsSettings()
        case .general: GeneralSettings()
        case .pricing: PricingSettings()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(SettingsCategory.allCases) { category in
                SidebarCategoryButton(
                    category: category,
                    isSelected: selectedCategory == category.id
                ) {
                    selectedCategory = category.id
                }
            }

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .frame(width: 156)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct SidebarCategoryButton: View {
    let category: SettingsCategory
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: category.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16)
                Text(category.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 6)
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .frame(maxWidth: .infinity)
            .background(selectionBackground)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var selectionBackground: Color {
        isSelected ? Color.accentColor : .clear
    }
}
