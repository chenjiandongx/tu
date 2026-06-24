import SwiftUI

struct PricingSettings: View {
    @Environment(WallViewModel.self) private var vm

    // Minute-resolution (not second-resolution) — refresh is a manual user action.
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = FormatLocale.posix
        f.unitsStyle = .abbreviated
        return f
    }()

    var body: some View {
        SettingsPage(
            title: "Pricing",
            subtitle: "Model prices used for cost calculations."
        ) {
            SettingsGroup(title: "Source") {
                SettingsRow("Provider", detail: "Remote catalog used when prices are refreshed.") {
                    Text("OpenRouter")
                        .foregroundStyle(.secondary)
                }
                SettingsDivider()
                // Endpoint URL dropped below the detail as a full-width third
                // line — SettingsRow's trailing slot squeezes it and truncates
                // despite the row having room. Mirrors SettingsRow typography
                // (title 12/medium, detail 11/secondary) and padding.
                VStack(alignment: .leading, spacing: 3) {
                    Text("Endpoint")
                        .font(.system(size: 12, weight: .medium))
                    Text("Bundled prices are used until a refresh succeeds.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("openrouter.ai/api/v1/models")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            SettingsGroup(title: "Refresh") {
                SettingsRow("Last updated", detail: "Manual refreshes update the App Support pricing file.") {
                    Text(lastUpdatedText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .multilineTextAlignment(.trailing)
                }
                SettingsDivider()
                SettingsRow("Update prices", detail: "Fetch the latest available prices from OpenRouter.") {
                    VStack(alignment: .trailing, spacing: 8) {
                        Button {
                            Task { await vm.refreshPricing() }
                        } label: {
                            if vm.isRefreshingPricing {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Refreshing")
                                }
                            } else {
                                Label("Refresh Now", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(vm.isRefreshingPricing)

                        if let err = vm.pricingErrorMessage {
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 260, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var lastUpdatedText: String {
        // Before the first successful refresh, fall back to the bundled
        // Pricing.json mtime so the row shows a real date instead of "Never
        // refreshed". Sidebar warning indicator still flags bundled state.
        let date = vm.pricingUpdatedAt ?? PricingStore.shared.bundledLastModified
        guard let date else {
            return "Never refreshed, using bundled prices"
        }
        // Absolute + relative: "2026-06-18 14:32 — 2m ago". Developer scans
        // the relative part for staleness; absolute is the audit trail.
        let absolute = Self.formatter.string(from: date)
        let relative = Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
        return "\(absolute) — \(relative)"
    }
}
