import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Environment(SettingsStore.self) private var settings
    @State private var launchAtLogin = false
    @State private var status: SMAppService.Status = .notRegistered
    @State private var draftUsername = ""

    var body: some View {
        SettingsPage(
            title: "General",
            subtitle: "Profile identity and startup behavior."
        ) {
            SettingsGroup(title: "Profile") {
                SettingsRow(
                    "Username",
                    detail: "Letters, digits, _ and - only."
                ) {
                    VStack(alignment: .trailing, spacing: 7) {
                        UsernameTextField(
                            text: $draftUsername,
                            placeholder: SettingsStore.defaultUsername,
                            onChange: persistDraft
                        )
                            .frame(width: 210, height: 24)
                    }
                }
            }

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
            draftUsername = settings.username
        }
        .onDisappear(perform: commitUsername)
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

    private func persistDraft(_ raw: String) {
        let clean = SettingsStore.sanitize(raw)
        if draftUsername != clean {
            draftUsername = clean
        }
        settings.updateUsername(clean)
    }

    private func commitUsername() {
        settings.updateUsername(draftUsername)
        draftUsername = settings.username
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
