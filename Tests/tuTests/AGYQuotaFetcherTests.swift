import Foundation
import Testing
@testable import tu

private struct StubAGYUsageRunner: AGYUsageCommandRunning {
    let result: AGYUsageCommandResult

    func runUsage() async -> AGYUsageCommandResult {
        result
    }
}

@Suite struct AGYQuotaFetcherTests {
    @Test func parsesGeminiPoolAndIgnoresThirdPartyPool() async {
        let payload = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {"id": "3p-weekly", "window": "weekly", "remaining_fraction": 0.05, "reset_time": "2026-12-09T00:00:00Z"},
                    {"id": "3p-5h", "window": "5h", "remaining_fraction": 0.10, "reset_time": "2026-12-04T06:00:00Z"}
                  ]
                },
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.6683, "reset_time": "2026-12-10T03:54:31Z"},
                    {"id": "gemini-5h", "window": "5h", "remaining_fraction": 0.6708, "reset_time": "2026-12-04T07:35:32Z"}
                  ]
                }
              ]
            }
          }
        }
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(quota.success)
        #expect(quota.credentialStatus == .valid)
        #expect(quota.tiers.count == 2)
        // Canonical ordering: 5h first, weekly second, regardless of JSON bucket order.
        #expect(quota.tiers[0].name == QuotaTier.fiveHour)
        #expect(abs(quota.tiers[0].utilization - 32.92) < 0.01)
        #expect(quota.tiers[0].resetsAt != nil)
        #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
        #expect(abs(quota.tiers[1].utilization - 33.17) < 0.01)
        #expect(quota.tiers[1].resetsAt != nil)
    }

    @Test func unusedBucketSuppressesEpochResetTimestamp() async {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {"id": "gemini-5h", "window": "5h", "remaining_fraction": 1, "reset_time": "1970-01-01T00:00:00Z"},
                    {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 1.0, "reset_time": "2026-12-10T03:54:31Z"}
                  ]
                }
              ]
            }
          }
        }
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(quota.success)
        #expect(quota.tiers.count == 2)
        #expect(quota.tiers[0].utilization == 0)
        #expect(quota.tiers[0].resetsAt == nil)
        #expect(quota.tiers[1].utilization == 0)
        #expect(quota.tiers[1].resetsAt == nil)
    }

    @Test func proto3OmittedRemainingFractionWithValidResetTreatsBucketAsExhausted() async {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {"id": "gemini-5h", "window": "5h", "reset_time": "2026-12-04T07:35:32Z"},
                    {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.4, "reset_time": "2026-12-10T03:54:31Z"}
                  ]
                }
              ]
            }
          }
        }
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(quota.success)
        #expect(quota.tiers.count == 2)
        #expect(quota.tiers[0].name == QuotaTier.fiveHour)
        #expect(quota.tiers[0].utilization == 100)
        #expect(quota.tiers[0].resetsAt != nil)
        #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
        #expect(abs(quota.tiers[1].utilization - 60.0) < 0.01)
    }

    @Test func missingRemainingFractionWithEpochResetIsSkipped() async {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {"id": "gemini-5h", "window": "5h", "reset_time": "1970-01-01T00:00:00Z"},
                    {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.5, "reset_time": "2026-12-10T03:54:31Z"}
                  ]
                }
              ]
            }
          }
        }
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(quota.success)
        #expect(quota.tiers.count == 1)
        #expect(quota.tiers[0].name == QuotaTier.weeklyLimit)
        #expect(quota.tiers[0].utilization == 50)
    }

    @Test func parsesJSONLineAfterLeadingStartupLogLines() async {
        let payload = """
        I1204 12:00:00.000 server.go:1] starting
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.25,"reset_time":"2026-12-04T07:35:32Z"}]}]}}}
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(quota.success)
        #expect(quota.tiers.count == 1)
        #expect(quota.tiers[0].name == QuotaTier.fiveHour)
        #expect(quota.tiers[0].utilization == 75)
    }

    @Test func missingGeminiGroupReturnsError() async {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {"id": "3p-5h", "window": "5h", "remaining_fraction": 0.5, "reset_time": "2026-12-04T07:35:32Z"}
                  ]
                }
              ]
            }
          }
        }
        """

        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(!quota.success)
        #expect(quota.tiers.isEmpty)
    }

    @Test func nonSuccessStatusReturnsError() async {
        let payload = #"{"status":"ERROR","command":{"name":"usage"}}"#
        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .completed(exitCode: 0, stdout: Data(payload.utf8))))
        let quota = await fetcher.fetch()

        #expect(!quota.success)
        #expect(quota.credentialStatus == .valid)
    }

    @Test func cliNotFoundReturnsNotFound() async {
        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .notFound))
        let quota = await fetcher.fetch()

        #expect(!quota.success)
        #expect(quota.credentialStatus == .notFound)
        #expect(quota.queriedAt == nil)
    }

    @Test func nonZeroExitDoesNotLeakStdout() async {
        let fetcher = AGYQuotaFetcher(
            runner: StubAGYUsageRunner(result: .completed(exitCode: 1, stdout: Data("secret-token-value".utf8)))
        )
        let quota = await fetcher.fetch()

        #expect(!quota.success)
        #expect(quota.credentialStatus == .valid)
        #expect(quota.credentialMessage == "AGY CLI exited with status 1")
    }

    @Test func timeoutReturnsError() async {
        let fetcher = AGYQuotaFetcher(runner: StubAGYUsageRunner(result: .timedOut))
        let quota = await fetcher.fetch()

        #expect(!quota.success)
        #expect(quota.credentialStatus == .valid)
        #expect(quota.credentialMessage == "AGY CLI timed out")
    }

    @Test func runnerResolvesExecutableInSearchDirectory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let bin = dir.appendingPathComponent("agy")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)

        let runner = AGYUsageCommandRunner(
            searchDirectories: [dir],
            cliStateURL: dir.appendingPathComponent("missing-state"),
            allowShellFallback: false
        )
        #expect(runner.resolveExecutable()?.standardizedFileURL == bin.standardizedFileURL)
    }

    @Test func runnerReturnsNotFoundWithoutBinaryOrLocalState() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("agy-missing-\(UUID().uuidString)")
        let runner = AGYUsageCommandRunner(
            searchDirectories: [missing],
            cliStateURL: missing,
            allowShellFallback: true
        )
        if case .notFound = await runner.runUsage() {
            // Expected fast-path without spawning a shell.
        } else {
            Issue.record("Expected .notFound when neither agy binary nor local CLI state exists")
        }
    }
}
