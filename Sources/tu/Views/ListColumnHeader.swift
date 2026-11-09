import SwiftUI

struct ListColumnHeader: View {
    let icon: String
    let title: String
    var showsCacheRate = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(.clear)
                .frame(width: 14)

            Text(title)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 2) {
                Text("Cost($)")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)

                if showsCacheRate {
                    Text("Cache(%)")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)
                }

                Text("Tokens")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }
}
