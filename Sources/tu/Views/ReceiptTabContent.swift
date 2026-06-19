import SwiftUI

struct ReceiptTabContent: View {
    @Environment(WallViewModel.self) private var vm
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        if let receipt = vm.receipt {
            let text = ReceiptText.render(receipt, username: settings.username)
            ZStack(alignment: .topTrailing) {
                ScrollView {
                    ReceiptView(text: text)
                        .frame(maxWidth: .infinity)
                        .padding(.top, ReceiptLayout.contentTopPadding)
                        .padding(.bottom, ReceiptLayout.contentBottomPadding)
                }
                .frame(height: ReceiptLayout.preferredScrollHeight(for: text))

                Button {
                    ReceiptExporter.copy(receipt: receipt, username: settings.username)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
                .frame(
                    width: ReceiptLayout.floatingCopyButtonSize,
                    height: ReceiptLayout.floatingCopyButtonSize
                )
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .help("Copy")
                .padding(.top, ReceiptLayout.floatingCopyButtonTopPadding)
                .padding(.trailing, ReceiptLayout.floatingCopyButtonTrailingPadding)
            }
        } else {
            emptyState
        }
    }

    private var emptyState: some View {
        Text("No usage data for this range / agent.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 200)
    }
}
