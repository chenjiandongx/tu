import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Environment(SettingsStore.self) private var settings
    @State private var launchAtLogin = false
    @State private var status: SMAppService.Status = .notRegistered
    @State private var draftUsername = ""

    var body: some View {
        Form {
            Section("Profile") {
                TextField("Username", text: $draftUsername)
                    .onSubmit {
                        settings.updateUsername(draftUsername)
                        draftUsername = settings.username
                    }
                Text("Letters, digits, _ and - only (max \(SettingsStore.maxUsernameLength)). Shown as @\(settings.username) on receipts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        applyToggle(newValue)
                    }
                if status == .requiresApproval {
                    Text("System permission required. Enable tu in System Settings → General → Login Items.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            refreshStatus()
            draftUsername = settings.username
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
