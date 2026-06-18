import ServiceManagement
import SwiftUI

struct GeneralTab: View {
    @State private var launchAtLogin = false
    @State private var status: SMAppService.Status = .notRegistered

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Open at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, newValue in
                    applyToggle(newValue)
                }

            if status == .requiresApproval {
                Text("System permission required. Enable tu in System Settings → General → Login Items.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { refreshStatus() }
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
