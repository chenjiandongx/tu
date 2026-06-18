import SwiftUI

struct PricingTab: View {
    @Environment(WallViewModel.self) private var vm

    // Hour-resolution (not second-resolution) — refresh is a manual user action.
    // Locale pinned to en_US_POSIX for stable formatting regardless of user region.
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pricing source: OpenRouter")
                        .font(.system(size: 12, weight: .medium))
                    Text(lastUpdatedText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await vm.refreshPricing() }
                } label: {
                    if vm.isRefreshingPricing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Refresh Now")
                    }
                }
                .disabled(vm.isRefreshingPricing)
            }

            if let err = vm.pricingErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lastUpdatedText: String {
        if let date = vm.pricingUpdatedAt {
            return "Last updated: \(Self.formatter.string(from: date))"
        }
        return "Never refreshed, using bundled prices"
    }
}
