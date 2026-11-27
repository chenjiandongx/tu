import Foundation
import Testing
@testable import tu

@Suite struct AgentDiagnosticsTests {
    @Test func parsesCommonVersionOutputs() {
        #expect(AgentVersionParser.displayVersion(from: "claude 1.0.43\n") == "Version 1.0.43")
        #expect(AgentVersionParser.displayVersion(from: "codex-cli 0.127.0") == "Version 0.127.0")
        #expect(AgentVersionParser.displayVersion(from: "opencode version v0.6.1") == "Version 0.6.1")
        #expect(AgentVersionParser.displayVersion(from: "1.15.13") == "Version 1.15.13")
        #expect(AgentVersionParser.displayVersion(from: "v2.3.4-beta.1") == "Version 2.3.4-beta.1")
        #expect(AgentVersionParser.displayVersion(from: "OpenCode V1.15") == "Version 1.15")
        #expect(AgentVersionParser.displayVersion(from: "codex 0.139.0+build.7") == "Version 0.139.0+build.7")
        #expect(AgentVersionParser.displayVersion(from: "warning\nclaude-code 1.0.43-rc.1+sha.abc") == "Version 1.0.43-rc.1+sha.abc")
    }

    @Test func parserFallsBackToRawOutputWhenNoVersionTokenExists() {
        #expect(AgentVersionParser.displayVersion(from: "") == "Version unavailable")
        #expect(AgentVersionParser.displayVersion(from: "command completed") == "command completed")
        #expect(AgentVersionParser.displayVersion(from: "updated at 2026-06-20") == "updated at 2026-06-20")
        #expect(AgentVersionParser.displayVersion(from: "\ncustom cli build\nextra") == "custom cli build")
    }

    @Test func supportedAgentsStayFixedAndOrdered() {
        let diagnostics = AgentDiagnosticsService(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/Users/tester"),
            fileExists: { _ in false },
            commandRunner: StubCommandRunner(probes: [:])
        )

        let rows = diagnostics.initialRows()

        #expect(rows.map(\.agent) == [.claudeCode, .codex, .openCode, .kimiCode, .zcode, .dsh, .agy])
        #expect(rows.map(\.name) == ["ClaudeCode", "Codex", "OpenCode", "KimiCode", "ZCode", "DSH", "AGY"])
        #expect(rows.map(\.versionText) == Array(repeating: "Checking...", count: 7))
        #expect(rows.last?.sessionsLocation == "~/.gemini/antigravity-cli/brain\n~/.gemini/antigravity/brain")
    }

    @Test func settingsCategoriesIncludeAgentsBetweenGeneralAndPricing() {
        #expect(SettingsCategory.allCases == [.general, .agents, .pricing, .about])
        #expect(SettingsCategory.agents.title == "Agents")
        #expect(SettingsCategory.agents.systemImage == "terminal")
    }

    @Test func loadRowsMapsVersionProbeStates() async {
        let diagnostics = AgentDiagnosticsService(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/Users/tester"),
            fileExists: { path in path.contains(".codex") },
            commandRunner: StubCommandRunner(probes: [
                "claude": .found("Version 1.0.43"),
                "codex": .installedButBroken,
                "opencode": .notFound,
                "kimi": .notFound
            ])
        )

        let rows = await diagnostics.loadRows()

        let expectedVersions = [
            "CLI not found", "Version 1.0.43", "Version unavailable",
            "CLI not found", "CLI not found", "CLI not found", "CLI not found"
        ]
        #expect(rows.map(\.versionText) == expectedVersions)
        #expect(rows.map(\.sessionsExist) == [false, false, true, false, false, false, false])
    }

    @Test(arguments: [[], ["antigravity-cli"], ["antigravity"], ["antigravity-cli", "antigravity"]])
    func agyRecognizesEitherSessionsLocation(directories: [String]) async throws {
        let diagnostics = AgentDiagnosticsService(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/Users/tester"),
            fileExists: { path in directories.contains { path == "/Users/tester/.gemini/\($0)/brain" } },
            commandRunner: StubCommandRunner(probes: ["agy": .found("Version 1.5.18")])
        )
        let row = try #require(diagnostics.initialRows().last)
        #expect(row.sessionsExist == !directories.isEmpty)
        #expect(row.sessionsLocation.components(separatedBy: "\n").count == 2)
        let loaded = await diagnostics.loadRows()
        #expect(loaded.first { $0.agent == .agy }?.versionText == "CLI Version 1.5.18")
        #expect(loaded.first { $0.agent == .agy }?.sessionsExist == !directories.isEmpty)
    }

    @Test func openCodeLocationKeepsExistingEnvironmentPrecedence() {
        let url = OpenCodeProvider.dataBaseURL(
            environment: [
                "XDG_DATA_HOME": "/tmp/xdg",
                "OPENCODE_DATA_DIR": "/tmp/opencode-explicit"
            ],
            homeDirectory: URL(fileURLWithPath: "/Users/tester")
        )

        #expect(url.path == "/tmp/xdg/opencode")
    }

    @Test func openCodeLocationUsesExplicitDataDirWhenXDGIsMissing() {
        let url = OpenCodeProvider.dataBaseURL(
            environment: ["OPENCODE_DATA_DIR": "/tmp/opencode-explicit"],
            homeDirectory: URL(fileURLWithPath: "/Users/tester")
        )

        #expect(url.path == "/tmp/opencode-explicit")
    }

    @Test func openCodeLocationFallsBackToDotLocalShare() {
        let url = OpenCodeProvider.dataBaseURL(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/Users/tester")
        )

        #expect(url.path == "/Users/tester/.local/share/opencode")
    }
}

private struct StubCommandRunner: AgentCommandRunning {
    let probes: [String: AgentVersionProbe]

    func probeVersion(toolName: String) async -> AgentVersionProbe {
        probes[toolName] ?? .notFound
    }
}
