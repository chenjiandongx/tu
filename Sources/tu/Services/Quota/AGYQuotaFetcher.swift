import Foundation

enum AGYUsageCommandResult: Sendable {
    case notFound
    case completed(exitCode: Int32, stdout: Data)
    case timedOut
    case launchFailed(String)
}

protocol AGYUsageCommandRunning: Sendable {
    func runUsage() async -> AGYUsageCommandResult
}

struct AGYUsageCommandRunner: AGYUsageCommandRunning {
    private let timeout: TimeInterval
    private let searchDirectories: [URL]
    private let cliStateURL: URL
    private let allowShellFallback: Bool

    init(
        timeout: TimeInterval = 15,
        searchDirectories: [URL]? = nil,
        cliStateURL: URL? = nil,
        allowShellFallback: Bool = true
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.timeout = timeout
        self.searchDirectories = searchDirectories ?? Self.defaultSearchDirectories(home: home)
        self.cliStateURL = cliStateURL ?? home.appendingPathComponent(".gemini/antigravity-cli")
        self.allowShellFallback = allowShellFallback
    }

    func resolveExecutable() -> URL? {
        let fm = FileManager.default
        for directory in searchDirectories {
            let candidate = directory.appendingPathComponent("agy")
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    func runUsage() async -> AGYUsageCommandResult {
        if let executable = resolveExecutable() {
            return await Self.runProcess(
                executableURL: executable,
                arguments: ["usage", "--json"],
                timeout: timeout,
                extraPathPrefix: executable.deletingLastPathComponent().path
            )
        }

        // Skip spawning a login shell when the user has neither `agy` in
        // standard directories nor local Antigravity CLI state.
        guard allowShellFallback, FileManager.default.fileExists(atPath: cliStateURL.path) else {
            return .notFound
        }

        let shell = Self.resolveShell(ProcessInfo.processInfo.environment["SHELL"])
        let result = await Self.runProcess(
            executableURL: URL(fileURLWithPath: shell.path),
            arguments: [shell.flag, "agy usage --json"],
            timeout: timeout
        )
        if case .completed(let exitCode, _) = result, exitCode == 127 {
            return .notFound
        }
        return result
    }

    private static func defaultSearchDirectories(home: URL) -> [URL] {
        var directories: [URL] = []
        let candidates = [
            home.appendingPathComponent(".local/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
            URL(fileURLWithPath: "/usr/bin"),
            URL(fileURLWithPath: "/bin")
        ]
        for dir in candidates {
            appendUnique(&directories, dir)
        }
        let pathEntries = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        for path in pathEntries where !path.isEmpty {
            appendUnique(&directories, URL(fileURLWithPath: path))
        }
        return directories
    }

    private static func appendUnique(_ directories: inout [URL], _ directory: URL) {
        let standardized = directory.standardizedFileURL
        if !directories.contains(standardized) {
            directories.append(standardized)
        }
    }

    private static func resolveShell(_ raw: String?) -> (path: String, flag: String) {
        guard let raw else { return ("/bin/sh", "-c") }
        switch URL(fileURLWithPath: raw).lastPathComponent {
        case "bash", "zsh": return (raw, "-lic")
        case "fish": return (raw, "-lc")
        case "sh", "dash": return (raw, "-c")
        default: return ("/bin/sh", "-c")
        }
    }

    private static func runProcess(
        executableURL: URL,
        arguments: [String],
        timeout: TimeInterval,
        extraPathPrefix: String? = nil
    ) async -> AGYUsageCommandResult {
        let process = Process()
        let stdoutPipe = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        // Null stdin prevents interactive prompts from hanging a headless launch;
        // discarding stderr avoids pipe deadlocks and keeps diagnostic noise out of UI messages.
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        if let extraPathPrefix {
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "\(extraPathPrefix):\(environment["PATH"] ?? "")"
            process.environment = environment
        }

        do {
            try process.run()
        } catch {
            return .launchFailed(error.localizedDescription)
        }

        let readHandle = stdoutPipe.fileHandleForReading
        return await withTaskGroup(of: AGYUsageCommandResult.self) { group in
            group.addTask {
                await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .utility).async {
                        let data = readHandle.readDataToEndOfFile()
                        process.waitUntilExit()
                        continuation.resume(returning: .completed(exitCode: process.terminationStatus, stdout: data))
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                if process.isRunning {
                    process.terminate()
                }
                return .timedOut
            }
            let first = await group.next() ?? .timedOut
            group.cancelAll()
            return first
        }
    }
}

// Antigravity subscription quota via `agy usage --json`. Delegating to the CLI
// reuses the user's local Antigravity login and OAuth refresh transparently.
// Only Google's own Gemini pool is surfaced; third-party model pools (3p-*) are ignored.
final class AGYQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .agy

    private let runner: any AGYUsageCommandRunning

    init(runner: any AGYUsageCommandRunning = AGYUsageCommandRunner()) {
        self.runner = runner
    }

    func fetch() async -> SubscriptionQuota {
        switch await runner.runUsage() {
        case .notFound:
            return Self.notFound()
        case .timedOut:
            return Self.error(status: .valid, message: "AGY CLI timed out")
        case .launchFailed:
            return Self.error(status: .valid, message: "Failed to launch AGY CLI")
        case .completed(let exitCode, let stdout):
            guard exitCode == 0 else {
                return Self.error(status: .valid, message: "AGY CLI exited with status \(exitCode)")
            }
            return parseOutput(stdout)
        }
    }

    func parseOutput(_ data: Data) -> SubscriptionQuota {
        guard let root = decodeRootObject(from: data) else {
            return Self.error(status: .valid, message: "Failed to parse AGY usage output")
        }

        if let status = root["status"] as? String, status != "SUCCESS" {
            return Self.error(status: .valid, message: "AGY usage returned status \(status)")
        }

        guard let command = root["command"] as? [String: Any],
              let commandData = command["data"] as? [String: Any],
              let groups = commandData["groups"] as? [[String: Any]]
        else {
            return Self.error(status: .valid, message: "Unexpected usage response shape")
        }

        guard let geminiGroup = groups.first(where: Self.isGeminiGroup),
              let buckets = geminiGroup["buckets"] as? [[String: Any]]
        else {
            return Self.error(status: .valid, message: "Missing Gemini quota group")
        }

        var fiveHour: QuotaTier?
        var weekly: QuotaTier?

        for bucket in buckets {
            guard let tierName = Self.tierName(for: bucket) else { continue }
            guard let tier = Self.parseBucket(bucket, tierName: tierName) else { continue }
            if tierName == QuotaTier.fiveHour {
                fiveHour = tier
            } else if tierName == QuotaTier.weeklyLimit {
                weekly = tier
            }
        }

        let tiers = [fiveHour, weekly].compactMap { $0 }
        guard !tiers.isEmpty else {
            return Self.error(status: .valid, message: "Unexpected usage response shape")
        }

        return SubscriptionQuota(
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: tiers,
            extraUsage: nil,
            error: nil,
            queriedAt: Date()
        )
    }

    // Prefer full-output JSON decode; fall back to the last JSON object line in
    // case CLI startup emitted non-JSON lines ahead of the payload.
    private func decodeRootObject(from data: Data) -> [String: Any]? {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return root
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let lineData = trimmed.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any]
            else { continue }
            return root
        }
        return nil
    }

    private static func isGeminiGroup(_ group: [String: Any]) -> Bool {
        if let name = group["name"] as? String, name.localizedCaseInsensitiveContains("gemini") {
            return true
        }
        if let buckets = group["buckets"] as? [[String: Any]] {
            return buckets.contains { ($0["id"] as? String)?.hasPrefix("gemini-") == true }
        }
        return false
    }

    private static func tierName(for bucket: [String: Any]) -> String? {
        if let id = bucket["id"] as? String {
            if id == "gemini-5h" { return QuotaTier.fiveHour }
            if id == "gemini-weekly" { return QuotaTier.weeklyLimit }
            // Ignore non-Gemini buckets even if a future response mixes pools.
            if !id.hasPrefix("gemini-") { return nil }
        }
        switch bucket["window"] as? String {
        case "5h": return QuotaTier.fiveHour
        case "weekly": return QuotaTier.weeklyLimit
        default: return nil
        }
    }

    private static func parseBucket(_ bucket: [String: Any], tierName: String) -> QuotaTier? {
        let parsedReset = Self.isoDate(bucket["reset_time"] as? String)
        // Unused buckets return Unix epoch ("1970-01-01T00:00:00Z") as a placeholder.
        let validReset = parsedReset.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }

        let remaining: Double
        if let raw = (bucket["remaining_fraction"] as? NSNumber)?.doubleValue {
            remaining = max(0.0, min(1.0, raw))
        } else if validReset != nil {
            // Proto3 JSON omits zero-valued floats; an exhausted bucket with a
            // real reset timestamp arrives without `remaining_fraction`.
            remaining = 0.0
        } else {
            return nil
        }

        let utilization = (1.0 - remaining) * 100.0
        let resetsAt = utilization > 0 ? validReset : nil
        return QuotaTier(name: tierName, utilization: utilization, resetsAt: resetsAt)
    }
}
