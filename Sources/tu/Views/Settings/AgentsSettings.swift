import SwiftUI

struct AgentsSettings: View {
    private let diagnostics: AgentDiagnosticsService
    @State private var rows: [AgentDiagnosticRow]

    init(diagnostics: AgentDiagnosticsService = AgentDiagnosticsService()) {
        self.diagnostics = diagnostics
        _rows = State(initialValue: diagnostics.initialRows())
    }

    var body: some View {
        SettingsPage(
            title: "Agents",
            subtitle: "Installed command line tools and session locations."
        ) {
            SettingsGroup(title: "Supported Agents") {
                ForEach(rows) { row in
                    AgentSettingsRow(row: row)
                    if row.id != rows.last?.id {
                        SettingsDivider()
                    }
                }
            }
        }
        .task {
            rows = await diagnostics.loadRows()
        }
    }
}

private struct AgentSettingsRow: View {
    let row: AgentDiagnosticRow

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AgentIconImage(
                image: AgentIcon.images[row.agent],
                sfFallback: row.agent.icon,
                size: 18
            )
            .frame(width: 24, height: 24)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(row.name)
                        .font(.system(size: 12, weight: .medium))
                    Text(row.versionText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Text(row.sessionsLocation)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(row.sessionsExist ? .secondary : .tertiary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .help(row.sessionsLocation)
                    .accessibilityLabel("Sessions location")
                    .accessibilityValue(row.sessionsLocation)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
