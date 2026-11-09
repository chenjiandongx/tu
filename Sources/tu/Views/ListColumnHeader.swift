import SwiftUI

struct ListColumnHeader: View {
    let icon: String
    let title: String
    var showsCacheRate = false
    // Invisible trailing column mirroring a row accessory (e.g. the project
    // drill-down chevron) so value columns stay aligned.
    var trailingSlotWidth: CGFloat = 0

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
                    .lineLimit(1)
                    .frame(width: 50, alignment: .trailing)

                if showsCacheRate {
                    // Proportional "Cache(%)" measures past 50pt at 11pt; 56
                    // is the matching row-value width in ModelListView.
                    Text("Cache(%)")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 56, alignment: .trailing)
                }

                Text("Tokens")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)

                if trailingSlotWidth > 0 {
                    Color.clear.frame(width: trailingSlotWidth)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }
}
