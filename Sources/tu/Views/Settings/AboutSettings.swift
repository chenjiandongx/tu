import AppKit
import SwiftUI

struct AboutSettings: View {
    var body: some View {
        SettingsPage(
            title: "About",
            subtitle: "Version and project information."
        ) {
            SettingsGroup(title: "Application") {
                HStack(spacing: 16) {
                    AboutAppIcon()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("tu")
                            .font(.system(size: 21, weight: .semibold))
                        Text("Version \(AppInfo.version) (\(AppInfo.gitSHA))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
            }

            SettingsGroup(title: "Credits") {
                SettingsRow("Author") {
                    Text("chenjiandongx")
                        .foregroundStyle(.secondary)
                }
                SettingsDivider()
                SettingsRow("License") {
                    Text("MIT License")
                        .foregroundStyle(.secondary)
                }
                SettingsDivider()
                SettingsRow("Repository") {
                    Text(verbatim: "github.com/chenjiandongx/tu")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct AboutAppIcon: View {
    var body: some View {
        if let url = Bundle.main.url(forResource: "tu", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
        } else {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
                .frame(width: 56, height: 56)
        }
    }
}
