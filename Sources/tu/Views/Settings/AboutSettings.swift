import AppKit
import SwiftUI

struct AboutSettings: View {
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    AboutAppIcon()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("tu").font(.title2).fontWeight(.bold)
                        Text("Version \(AppInfo.version) (\(AppInfo.gitSHA))")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            Section("Credits") {
                LabeledContent("Author", value: "chenjiandongx")
            }
        }
        .formStyle(.grouped)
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
