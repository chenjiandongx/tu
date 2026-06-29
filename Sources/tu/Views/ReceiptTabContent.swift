import SwiftUI

struct ReceiptTabContent: View {
    @Environment(WallViewModel.self) private var vm
    @Environment(SettingsStore.self) private var settings

    @State private var presentingExporter = false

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

                floatingButtons(receipt: receipt)
            }
        } else {
            emptyState
        }
    }

    private func floatingButtons(receipt: UsageReceipt) -> some View {
        VStack(spacing: ReceiptLayout.floatingButtonsSpacing) {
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

            Button {
                presentingExporter = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.down")
                    .labelStyle(.iconOnly)
            }
            .frame(
                width: ReceiptLayout.floatingExportButtonSize,
                height: ReceiptLayout.floatingExportButtonSize
            )
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Export as PNG")
            .popover(isPresented: $presentingExporter) {
                ExportReceiptImagePopover(
                    receipt: receipt,
                    username: settings.username,
                    onSave: { theme in
                        presentingExporter = false
                        // Dismiss popover first — sheets on popovers crash AppKit.
                        DispatchQueue.main.async {
                            _ = try? ReceiptExporter.savePNG(
                                receipt: receipt,
                                username: settings.username,
                                theme: theme
                            )
                        }
                    },
                    onCancel: {
                        presentingExporter = false
                    }
                )
            }
        }
        .padding(.top, ReceiptLayout.floatingCopyButtonTopPadding)
        .padding(.trailing, ReceiptLayout.floatingCopyButtonTrailingPadding)
    }

    private var emptyState: some View {
        Text("No usage data for this range / agent.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 200)
    }
}
