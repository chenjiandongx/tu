import SwiftUI

struct PricingSettings: View {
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
        Form {
            Section("Source") {
                LabeledContent("Provider", value: "OpenRouter")
                LabeledContent("Endpoint", value: "openrouter.ai/api/v1/models")
            }
            Section("Refresh") {
                LabeledContent("Last updated", value: lastUpdatedText)
                Button {
                    Task { await vm.refreshPricing() }
                } label: {
                    if vm.isRefreshingPricing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Refreshing…")
                        }
                    } else {
                        Text("Refresh Now")
                    }
                }
                .disabled(vm.isRefreshingPricing)
                if let err = vm.pricingErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var lastUpdatedText: String {
        if let date = vm.pricingUpdatedAt {
            return Self.formatter.string(from: date)
        }
        return "Never refreshed, using bundled prices"
    }
}
