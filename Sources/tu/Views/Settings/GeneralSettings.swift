import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @State private var launchAtLogin = false
    @State private var status: SMAppService.Status = .notRegistered

    var body: some View {
        SettingsPage(
            title: "General",
            subtitle: "Startup behavior."
        ) {
            SettingsGroup(title: "Startup") {
                SettingsRow(
                    "Open at Login",
                    detail: startupDetail
                ) {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: launchAtLogin) { _, newValue in
                            applyToggle(newValue)
                        }
                }
                if status == .requiresApproval {
                    SettingsDivider()
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("System permission required. Enable tu in System Settings > General > Login Items.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                }
            }
        }
        .onAppear {
            refreshStatus()
        }
    }

    private var startupDetail: String {
        switch status {
        case .enabled:
            "tu starts automatically after you sign in."
        case .requiresApproval:
            "macOS needs approval before tu can open at login."
        default:
            "Start tu automatically when you sign in to this Mac."
        }
    }

    private func refreshStatus() {
        let current = SMAppService.mainApp.status
        status = current
        launchAtLogin = current == .enabled
    }

    private func applyToggle(_ on: Bool) {
        let service = SMAppService.mainApp
        if on {
            do {
                try service.register()
            } catch {
                status = service.status
                launchAtLogin = service.status == .enabled
                return
            }
        } else {
            try? service.unregister()
        }
        status = service.status
        launchAtLogin = service.status == .enabled
    }
}
