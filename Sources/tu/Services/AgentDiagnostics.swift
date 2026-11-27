import Foundation

struct AgentDiagnosticRow: Identifiable, Equatable {
    let agent: Agent
    let name: String
    let versionText: String
    let sessionsLocation: String
    let sessionsExist: Bool

    var id: Agent { agent }
}

enum AgentVersionParser {
    static func displayVersion(from output: String) -> String {
        let pattern = #"(?i)\bv?\d+(?:\.\d+){1,3}(?:-[0-9A-Za-z][0-9A-Za-z._-]*)?(?:\+[0-9A-Za-z][0-9A-Za-z._-]*)?\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range, in: output) else {
            return rawDisplayText(from: output)
        }

        let token = String(output[range])
        let normalized = token.lowercased().hasPrefix("v") ? String(token.dropFirst()) : token
        return "Version \(normalized)"
    }

    private static func rawDisplayText(from output: String) -> String {
        let line = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        return line ?? "Version unavailable"
    }
}

enum AgentVersionProbe: Equatable, Sendable {
    case found(String)
    case installedButBroken
    case notFound
}

protocol AgentCommandRunning: Sendable {
    func probeVersion(toolName: String) async -> AgentVersionProbe
}

struct AgentVersionCommandRunner: AgentCommandRunning {
    private let timeout: TimeInterval

    init(timeout: TimeInterval = 2) {
        self.timeout = timeout
    }

    func probeVersion(toolName: String) async -> AgentVersionProbe {
        let directories = searchDirectories(toolName: toolName)
        let pathPrefix = directories.map(\.path).joined(separator: ":")

        let shellProbe = await runThroughUserShell(toolName: toolName, pathPrefix: pathPrefix)
        switch shellProbe {
        case .found:
            return shellProbe
        case .installedButBroken:
            let directProbe = await scanKnownLocations(toolName: toolName, directories: directories)
            if case .found = directProbe {
                return directProbe
            }
            return shellProbe
        case .notFound:
            return await scanKnownLocations(toolName: toolName, directories: directories)
        }
    }

    private func runThroughUserShell(toolName: String, pathPrefix: String) async -> AgentVersionProbe {
        let resolved = Self.resolveShell(ProcessInfo.processInfo.environment["SHELL"])
        let output = await run(
            executableURL: URL(fileURLWithPath: resolved.path),
            arguments: [resolved.flag, "\(toolName) --version"],
            extraPathPrefix: pathPrefix
        )
        return probe(from: output)
    }

    private func scanKnownLocations(toolName: String, directories: [URL]) async -> AgentVersionProbe {
        var sawBroken = false
        for directory in directories {
            let executableURL = directory.appendingPathComponent(toolName)
            guard FileManager.default.isExecutableFile(atPath: executableURL.path) else { continue }
            let output = await run(
                executableURL: executableURL,
                arguments: ["--version"],
                extraPathPrefix: directory.path
            )
            switch probe(from: output) {
            case .found(let version):
                return .found(version)
            case .installedButBroken:
                sawBroken = true
            case .notFound:
                continue
            }
        }
        return sawBroken ? .installedButBroken : .notFound
    }

    private func searchDirectories(toolName: String) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var directories: [URL] = []

        appendUnique(&directories, home.appendingPathComponent(".local/bin"))
        appendUnique(&directories, home.appendingPathComponent(".npm-global/bin"))
        appendUnique(&directories, home.appendingPathComponent("n/bin"))
        appendUnique(&directories, home.appendingPathComponent(".volta/bin"))
        appendUnique(&directories, home.appendingPathComponent(".local/share/mise/shims"))
        appendExistingChildBins(
            from: home.appendingPathComponent(".local/share/mise/installs/node"),
            to: &directories
        )

        appendUnique(&directories, URL(fileURLWithPath: "/opt/homebrew/bin"))
        appendUnique(&directories, URL(fileURLWithPath: "/usr/local/bin"))
        appendUnique(&directories, URL(fileURLWithPath: "/usr/bin"))
        appendUnique(&directories, URL(fileURLWithPath: "/bin"))

        appendExistingChildBins(
            from: home.appendingPathComponent(".local/state/fnm_multishells"),
            to: &directories
        )
        appendExistingChildBins(
            from: home.appendingPathComponent(".nvm/versions/node"),
            to: &directories
        )

        if toolName == "opencode" {
            appendOpenCodeSearchDirectories(to: &directories, home: home)
        }
        if toolName == "kimi" {
            // Kimi Code installs its CLI to ~/.kimi-code/bin, which the
            // installer does not add to PATH.
            appendUnique(&directories, home.appendingPathComponent(".kimi-code/bin"))
        }

        let pathEntries = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        for path in pathEntries where !path.isEmpty {
            appendUnique(&directories, URL(fileURLWithPath: path))
        }

        return directories
    }

    private func appendOpenCodeSearchDirectories(to directories: inout [URL], home: URL) {
        let environment = ProcessInfo.processInfo.environment
        if let installDir = environment["OPENCODE_INSTALL_DIR"], !installDir.isEmpty {
            appendUnique(&directories, URL(fileURLWithPath: installDir))
        }
        if let xdgBin = environment["XDG_BIN_DIR"], !xdgBin.isEmpty {
            appendUnique(&directories, URL(fileURLWithPath: xdgBin))
        }
        if let goPath = environment["GOPATH"], !goPath.isEmpty {
            for path in goPath.split(separator: ":").map(String.init) where !path.isEmpty {
                appendUnique(&directories, URL(fileURLWithPath: path).appendingPathComponent("bin"))
            }
        }
        appendUnique(&directories, home.appendingPathComponent("bin"))
        appendUnique(&directories, home.appendingPathComponent(".opencode/bin"))
        appendUnique(&directories, home.appendingPathComponent(".bun/bin"))
        appendUnique(&directories, home.appendingPathComponent("go/bin"))
    }

    private func appendExistingChildBins(from parent: URL, to directories: inout [URL]) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: parent,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        for entry in entries {
            appendUnique(&directories, entry.appendingPathComponent("bin"))
        }
    }

    private func appendUnique(_ directories: inout [URL], _ directory: URL) {
        let standardized = directory.standardizedFileURL
        if !directories.contains(standardized) {
            directories.append(standardized)
        }
    }

    // terminationHandler + sibling timeout task avoids parking a cooperative-thread-pool
    // worker on every probe call. First task to finish wins; the other is cancelled.
    private func run(executableURL: URL, arguments: [String], extraPathPrefix: String?) async -> ProcessOutput? {
        let process = Process()
        let stdout = Pipe()
        let stderr = Pipe()

        process.executableURL = executableURL
        process.arguments = arguments
        process.standardOutput = stdout
        process.standardError = stderr

        if let extraPathPrefix {
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "\(extraPathPrefix):\(environment["PATH"] ?? "")"
            process.environment = environment
        }

        do {
            try process.run()
        } catch {
            return nil
        }

        return await withTaskGroup(of: ProcessOutput.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<ProcessOutput, Never>) in
                    process.terminationHandler = { _ in
                        continuation.resume(returning: ProcessOutput(
                            statusCode: process.terminationStatus,
                            stdout: String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "",
                            stderr: String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        ))
                    }
                }
            }

            group.addTask {
                try? await Task.sleep(for: .seconds(self.timeout))
                if process.isRunning {
                    process.terminate()
                }
                return ProcessOutput(statusCode: 124, stdout: "", stderr: "timed out")
            }

            let result = await group.next() ?? ProcessOutput(statusCode: 124, stdout: "", stderr: "timed out")
            group.cancelAll()
            return result
        }
    }

    private func probe(from output: ProcessOutput?) -> AgentVersionProbe {
        guard let output else { return .notFound }

        let stdout = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let stderr = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if output.statusCode == 0 {
            let raw = stdout.isEmpty ? stderr : stdout
            guard !raw.isEmpty else { return .notFound }
            return .found(AgentVersionParser.displayVersion(from: raw))
        }

        let detail = stderr.isEmpty ? stdout : stderr
        if output.statusCode == 127 || detail.isEmpty {
            return .notFound
        }
        return .installedButBroken
    }

    // Supported user shells and their login-shell invocation flag. Adding a
    // shell = add a case + a flag mapping; the switch stays exhaustive.
    private enum Shell: String {
        case sh, bash, zsh, fish, dash

        init?(path: String) {
            let name = URL(fileURLWithPath: path).lastPathComponent
            self.init(rawValue: name)
        }

        var defaultFlag: String {
            switch self {
            case .sh, .dash: "-c"
            case .fish: "-lc"
            case .bash, .zsh: "-lic"
            }
        }
    }

    private static func resolveShell(_ raw: String?) -> (path: String, flag: String) {
        if let raw, let shell = Shell(path: raw) {
            return (raw, shell.defaultFlag)
        }
        return ("/bin/sh", Shell.sh.defaultFlag)
    }
}

private struct ProcessOutput {
    let statusCode: Int32
    let stdout: String
    let stderr: String
}

struct AgentDiagnosticsService: Sendable {
    private struct Definition: Sendable {
        let agent: Agent
        let executableName: String
        let sessionsLocation: URL
        var additionalSessionsLocations: [URL] = []
    }

    private let environment: [String: String]
    private let homeDirectory: URL
    private let fileExists: @Sendable (String) -> Bool
    private let commandRunner: any AgentCommandRunning

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        commandRunner: any AgentCommandRunning = AgentVersionCommandRunner()
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.fileExists = fileExists
        self.commandRunner = commandRunner
    }

    func initialRows() -> [AgentDiagnosticRow] {
        definitions().map { row(for: $0, versionText: "Checking...") }
    }

    func loadRows() async -> [AgentDiagnosticRow] {
        await withTaskGroup(of: AgentDiagnosticRow.self) { group in
            for definition in definitions() {
                group.addTask {
                    let versionText = await versionText(for: definition)
                    return row(for: definition, versionText: versionText)
                }
            }

            var rows: [AgentDiagnosticRow] = []
            for await row in group {
                rows.append(row)
            }
            return rows.sorted { $0.agent.rawValue < $1.agent.rawValue }
        }
    }

    private func row(for definition: Definition, versionText: String) -> AgentDiagnosticRow {
        let locations = [definition.sessionsLocation] + definition.additionalSessionsLocations
        return AgentDiagnosticRow(
            agent: definition.agent,
            name: definition.agent.displayName,
            versionText: versionText,
            sessionsLocation: locations.map(displayPath).joined(separator: "\n"),
            sessionsExist: locations.contains { fileExists($0.path) }
        )
    }

    private func versionText(for definition: Definition) async -> String {
        switch await commandRunner.probeVersion(toolName: definition.executableName) {
        case .found(let version):
            return definition.agent == .agy ? "CLI \(version)" : version
        case .installedButBroken:
            return definition.agent == .agy ? "CLI version unavailable" : "Version unavailable"
        case .notFound:
            return "CLI not found"
        }
    }

    private func definitions() -> [Definition] {
        let home = homeDirectory
        let env = environment
        return [
            Definition(
                agent: .claudeCode,
                executableName: "claude",
                sessionsLocation: home.appendingPathComponent(".claude/projects")
            ),
            Definition(
                agent: .codex,
                executableName: "codex",
                sessionsLocation: home.appendingPathComponent(".codex/sessions")
            ),
            Definition(
                agent: .openCode,
                executableName: "opencode",
                sessionsLocation: OpenCodeProvider.dataBaseURL(environment: env, homeDirectory: home)
                    .appendingPathComponent("opencode.db")
            ),
            Definition(
                agent: .kimiCode,
                executableName: "kimi",
                sessionsLocation: home.appendingPathComponent(".kimi-code/sessions")
            ),
            Definition(
                agent: .zcode,
                executableName: "zcode",
                sessionsLocation: home.appendingPathComponent(".zcode/cli/db/db.sqlite")
            ),
            Definition(
                agent: .dsh,
                executableName: "dsh",
                sessionsLocation: home.appendingPathComponent(".dsh/sessions")
            ),
            Definition(
                agent: .agy,
                executableName: "agy",
                sessionsLocation: home.appendingPathComponent(".gemini/antigravity-cli/brain"),
                additionalSessionsLocations: [home.appendingPathComponent(".gemini/antigravity/brain")]
            )
        ]
    }

    private func displayPath(_ url: URL) -> String {
        let home = homeDirectory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
