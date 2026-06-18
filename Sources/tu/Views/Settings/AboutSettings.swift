import SwiftUI

struct AboutSettings: View {
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tint)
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
