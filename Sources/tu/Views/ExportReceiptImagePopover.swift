import AppKit
import SwiftUI

// Parent owns presentation state; callbacks notify on save/cancel.
struct ExportReceiptImagePopover: View {
    let receipt: UsageReceipt
    let username: String
    let onSave: (ReceiptTheme) -> Void
    let onCancel: () -> Void

    @State private var selected: ReceiptTheme = .classic
    @State private var previewImage: NSImage?

    var body: some View {
        VStack(spacing: 10) {
            Text("Export as PNG")
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                themeList
                Divider()
                preview
            }

            HStack {
                Button("Cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save…") { onSave(selected) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .frame(width: 420)
        .onAppear { renderPreview() }
        .onChange(of: selected) { _, _ in renderPreview() }
    }

    private var themeList: some View {
        VStack(spacing: 1) {
            ForEach(ReceiptTheme.allCases) { theme in
                themeRow(theme)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .frame(width: 100)
    }

    private func themeRow(_ theme: ReceiptTheme) -> some View {
        let isSelected = selected == theme
        return Button {
            selected = theme
        } label: {
            Text(theme.displayName)
                .font(.system(size: 11))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .padding(.horizontal, 8)
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(theme.displayName)
    }

    @ViewBuilder
    private var preview: some View {
        if let image = previewImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: ReceiptLayout.exportPopoverPreviewHeight, maxHeight: ReceiptLayout.exportPopoverPreviewHeight)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: ReceiptLayout.exportPopoverPreviewHeight, maxHeight: ReceiptLayout.exportPopoverPreviewHeight)
        }
    }

    private func renderPreview() {
        let card = ReceiptCardView(theme: selected, receipt: receipt, username: username)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2.0
        previewImage = renderer.nsImage
    }
}
