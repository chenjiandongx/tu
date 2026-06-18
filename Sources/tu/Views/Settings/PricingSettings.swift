import SwiftUI

struct PricingSettings: View {
    @Environment(WallViewModel.self) private var vm

    // Minute-resolution (not second-resolution) — refresh is a manual user action.
    // Locale pinned to en_US_POSIX for stable formatting regardless of user region.
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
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
        guard let date = vm.pricingUpdatedAt else {
            return "Never refreshed, using bundled prices"
        }
        // Absolute + relative: "2026-06-18 14:32 — 2m ago". Developer scans
        // the relative part for staleness; absolute is the audit trail.
        let absolute = Self.formatter.string(from: date)
        let relative = Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
        return "\(absolute) — \(relative)"
    }
}
