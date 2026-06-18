import SwiftUI

struct AboutTab: View {
    var body: some View {
        VStack(alignment: .leading) {
            Text("tu")
                .font(.title2)
                .fontWeight(.bold)
            Text("Version \(AppInfo.version) (\(AppInfo.gitSHA))")
                .foregroundStyle(.secondary)
            Spacer()
            Text("Author: chenjiandongx")
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
