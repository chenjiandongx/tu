import SwiftUI

struct ReceiptTabContent: View {
    @Environment(WallViewModel.self) private var vm

    var body: some View {
        VStack(spacing: 8) {
            exportHeader
            if let receipt = vm.receipt {
                ScrollView {
                    ReceiptView(receipt: receipt)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .frame(maxHeight: 420)
            } else {
                emptyState
            }
            actionButtons
        }
    }

    private var exportHeader: some View {
        HStack(spacing: 6) {
            Text("Exporting:")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(summaryText)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
    }

    private var summaryText: String {
        "\(vm.selectedTimeRange.displayName) · \(vm.selectedAgent.displayName)"
    }

    private var emptyState: some View {
        Text("No usage data for this range / agent.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 200)
    }

    private var actionButtons: some View {
        HStack {
            Spacer()
            Button {
                if let receipt = vm.receipt {
                    ReceiptExporter.copyPNG(receipt: receipt)
                }
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .disabled(vm.receipt == nil)
            Button {
                if let receipt = vm.receipt {
                    ReceiptExporter.savePNG(receipt: receipt)
                }
            } label: {
                Label("Save PNG", systemImage: "square.and.arrow.down")
            }
            .disabled(vm.receipt == nil)
        }
        .font(.system(size: 12))
    }
}
