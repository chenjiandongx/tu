import Foundation
import Testing
@testable import tu

// All fetcher tests share MockURLProtocol.handler — global mutable static.
// @Suite(.serialized) keeps tests within this suite sequential;
// withTestSerializer gates across suites that touch the same handler or
// other process-global singletons (e.g. PricingEngine.shared).
//
// Using one big serialized suite keeps tests within it sequential, but loses
// per-provider grouping in the test output naming. We prefix each test name
// with the provider instead.

// swiftlint:disable file_length
@Suite(.serialized)
// swiftlint:disable:next type_body_length
struct QuotaFetcherTests {
    // MARK: - Claude

    @Test func claudeParsesFiveHourAndSevenDay() async throws {
        try await withTestSerializer {
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{"accessToken":"test-token","expiresAt":"2099-01-01T00:00:00Z"}}
            """, prefix: "claude-creds")
            MockURLProtocol.handler = { req in
                let body = """
                {"five_hour":{"utilization":42.5,"resets_at":"2026-06-16T14:30:00Z"},
                 "seven_day":{"utilization":48.0,"resets_at":"2026-06-20T00:00:00Z"}}
                """
                let data = Data(body.utf8)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (data, resp)
            }
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].utilization == 42.5)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[1].name == QuotaTier.sevenDay)
        }
    }

    @Test func claudeParsesExtraUsage() async throws {
        try await withTestSerializer {
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{"accessToken":"test-token","expiresAt":"2099-01-01T00:00:00Z"}}
            """, prefix: "claude-creds")
            MockURLProtocol.handler = { req in
                let body = """
                {"five_hour":{"utilization":42.5},
                 "extra_usage":{"is_enabled":true,"monthly_limit":100.0,"used_credits":25.0,"utilization":25.0,"currency":"USD"}}
                """
                let data = Data(body.utf8)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (data, resp)
            }
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.extraUsage?.isEnabled == true)
            #expect(quota.extraUsage?.monthlyLimit == 100.0)
            #expect(quota.extraUsage?.usedCredits == 25.0)
        }
    }

    @Test func claudeExpiredTokenSkipsAPI() async throws {
        try await withTestSerializer {
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{"accessToken":"test-token","expiresAt":"2000-01-01T00:00:00Z"}}
            """, prefix: "claude-creds")
            var apiCalled = false
            MockURLProtocol.handler = { req in
                apiCalled = true
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
            #expect(!quota.success)
            #expect(!apiCalled)
        }
    }

    @Test func claudeHTTP401ReturnsExpired() async throws {
        try await withTestSerializer {
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{"accessToken":"test-token","expiresAt":"2099-01-01T00:00:00Z"}}
            """, prefix: "claude-creds")
            MockURLProtocol.handler = { _ in
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
        }
    }

    @Test func claudeMissingAccessTokenIsParseError() async throws {
        try await withTestSerializer {
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{}}
            """, prefix: "claude-creds")
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .parseError)
        }
    }

    @Test func claudeMissingCredentialsFileIsNotFound() async {
        await withTestSerializer {
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: URL(fileURLWithPath: "/nonexistent/claude.json"),
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func claudeExpiresAtAsUnixMillis() async throws {
        try await withTestSerializer {
            // 2099-01-01 in millis > 1e12 threshold.
            let creds = try tempFile(containing: """
            {"claudeAiOauth":{"accessToken":"test-token","expiresAt":4070985600000}}
            """, prefix: "claude-creds")
            let fetcher = ClaudeQuotaFetcher(
                credentialsPath: creds,
                apiClient: APIClient(session: makeStubbedSession()),
                keychainReader: { _ in nil }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"five_hour":{"utilization":1.0}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
        }
    }

    // MARK: - Codex

    @Test func codexApikeyModeIsNotFound() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"apikey"}
            """, prefix: "codex-auth")
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func codexMissingTokensIsParseError() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt"}
            """, prefix: "codex-auth")
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .parseError)
            #expect(quota.credentialMessage?.contains("No tokens") == true)
        }
    }

    @Test func codexMissingAccessTokenIsParseError() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"account_id":"abc"}}
            """, prefix: "codex-auth")
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .parseError)
        }
    }

    @Test func codexParsesPrimaryAndSecondaryWindows() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc","account_id":"acc-1"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "acc-1")
                #expect(req.value(forHTTPHeaderField: "User-Agent") == "codex-cli")
                let body = """
                {"rate_limit":{"primary_window":{"used_percent":76.0,"limit_window_seconds":18000,"reset_at":1800000000},"secondary_window":{"used_percent":19.0,"limit_window_seconds":604800,"reset_at":1810000000}}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 76.0)
            #expect(quota.tiers[1].name == QuotaTier.sevenDay)
            #expect(quota.tiers[1].utilization == 19.0)
        }
    }

    @Test(arguments: [("plus", "ChatGPT (Plus)"), ("prolite", "ChatGPT (Pro)")])
    func codexExtractsPlanFromIdToken(plan: String, displayName: String) async throws {
        try await withTestSerializer {
            let jwt = makeJWT(payload: [
                "https://api.openai.com/auth": ["chatgpt_plan_type": plan] as Any
            ])
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc","id_token":"\(jwt)"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { _ in
                let body = """
                {"rate_limit":{"primary_window":{"used_percent":50.0,"limit_window_seconds":18000}}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.credentialMessage == plan)
            #expect(fetcher.agent.displayName(plan: quota.credentialMessage) == displayName)
        }
    }

    @Test func codexMissingIdTokenLeavesPlanNil() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { _ in
                let body = """
                {"rate_limit":{"primary_window":{"used_percent":50.0,"limit_window_seconds":18000}}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.credentialMessage == nil)
            #expect(fetcher.agent.displayName(plan: quota.credentialMessage) == "ChatGPT")
        }
    }

    @Test func codexMissingAccountIDIgnored() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "ChatGPT-Account-Id") == nil)
                let body = """
                {"rate_limit":{"primary_window":{"used_percent":50.0,"limit_window_seconds":18000}}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 1)
        }
    }

    @Test func codexHTTP401ReturnsExpired() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc","account_id":"acc"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { _ in
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
        }
    }

    @Test func codexMissingRateLimitReturnsError() async throws {
        try await withTestSerializer {
            let auth = try tempFile(containing: """
            {"auth_mode":"chatgpt","tokens":{"access_token":"abc"}}
            """, prefix: "codex-auth")
            MockURLProtocol.handler = { _ in
                let body = """
                {"unrelated":{}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let fetcher = CodexQuotaFetcher(
                authPath: auth,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(quota.credentialMessage?.contains("rate_limit") == true)
        }
    }

    // MARK: - GLM

    @Test func glmNoCredentialsReturnsNotFound() async {
        await withTestSerializer {
            unsetenv("ZHIPU_API_KEY")
            unsetenv("ZAI_API_KEY")
            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func glmSingleTierResponse() async throws {
        await withTestSerializer {
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "Authorization") == "test-key")
                #expect(req.value(forHTTPHeaderField: "Content-Type") == "application/json")
                let body = """
                {"success":true,"data":{"level":"Max","limits":[{"type":"TOKENS_LIMIT","percentage":74.0,"nextResetTime":1718500000000}]}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 1)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 74.0)
            #expect(quota.credentialMessage == "Max")
        }
    }

    @Test func glmTwoTierResponseSortsByResetTime() async throws {
        await withTestSerializer {
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"success":true,"data":{"limits":[
                  {"type":"TOKENS_LIMIT","percentage":31.0,"nextResetTime":1718900000000},
                  {"type":"TOKENS_LIMIT","percentage":74.0,"nextResetTime":1718500000000}
                ]}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 74.0)
            #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
            #expect(quota.tiers[1].utilization == 31.0)
        }
    }

    @Test func glmBusinessErrorPopulatedFromMsg() async throws {
        await withTestSerializer {
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"success":false,"msg":"Service unavailable"}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(quota.credentialMessage?.contains("Service unavailable") == true)
        }
    }

    @Test func glmHTTP401TriggersFallbackToSecondHost() async throws {
        await withTestSerializer {
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                if callCount == 1 {
                    let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                    return (Data(), resp)
                }
                let body = """
                {"success":true,"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":50.0}]}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(callCount == 2)
        }
    }

    @Test func glmBothHostsFailReturnsAuthErrorFirst() async throws {
        await withTestSerializer {
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                let code = callCount == 1 ? 401 : 500
                let resp = HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(quota.credentialStatus == .expired)
        }
    }

    @Test func glmNonFallbackErrorReturnsImmediately() async throws {
        await withTestSerializer {
            // 404 is NOT a fallback trigger per the plan — only 401/403, 5xx, network,
            // or auth-keyword business errors. So the second host isn't tried.
            setenv("ZAI_API_KEY", "test-key", 1)
            defer { unsetenv("ZAI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let fetcher = GLMQuotaFetcher(
                openCode: store,
                apiClient: APIClient(session: makeStubbedSession())
            )
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                // First (and only) host: 404.
                let resp = HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(callCount == 1)
            #expect(quota.credentialMessage?.contains("HTTP 404") == true)
        }
    }

    // MARK: - Kimi

    // Fixture mirrors the live /coding/v1/usages response: counters are
    // decimal strings, the long window lives under `usages` with used_ratio,
    // and detail.resetTime carries fractional seconds.
    @Test func kimiParsesTwoTiers() async throws {
        await withTestSerializer {
            setenv("KIMI_API_KEY", "test-key", 1)
            defer { unsetenv("KIMI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let settings = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
            let fetcher = KimiQuotaFetcher(
                openCode: store,
                claudeSettings: settings,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
                let body = """
                {"limits":[{"window":{"duration":300,"timeUnit":"TIME_UNIT_MINUTE"},
                             "detail":{"limit":"100","used":"33","remaining":"67","resetTime":"2026-10-14T03:43:28.266966Z"}}],
                 "usages":{"limit_5h":{"used_ratio":0.3341,"reset_time":"2026-10-14T03:43:27Z"},
                           "limit_month_total":{"used_ratio":0.0935,"reset_time":"2026-11-13T00:00:00Z"},
                           "limit_month_code":{"used_ratio":0.0935,"reset_time":"2026-11-13T00:00:00Z"}}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(abs(quota.tiers[0].utilization - 33.41) < 0.001)
            #expect(quota.tiers[0].resetsAt != nil)
            #expect(quota.tiers[1].name == QuotaTier.monthlyLimit)
            #expect(abs(quota.tiers[1].utilization - 9.35) < 0.001)
            #expect(quota.tiers[1].resetsAt != nil)
        }
    }

    // Pre-`usages` shape: limits[].detail + top-level `usage`, string counters.
    @Test func kimiLegacyShapeParsesViaFallback() async throws {
        await withTestSerializer {
            setenv("KIMI_API_KEY", "test-key", 1)
            defer { unsetenv("KIMI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let settings = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
            let fetcher = KimiQuotaFetcher(
                openCode: store,
                claudeSettings: settings,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { req in
                let body = """
                {"limits":[{"detail":{"limit":"100","remaining":"38","resetTime":"2026-06-16T14:30:00Z"}}],
                 "usage":{"limit":"500","remaining":"295","resetTime":"2026-06-20T00:00:00Z"}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 62.0)
            #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
            #expect(quota.tiers[1].utilization == 41.0)
        }
    }

    // A fresh 5h window may come back as a limits row with only the window
    // descriptor; usages.limit_5h still carries the ratio.
    @Test func kimiFreshWindowWithoutDetail() async throws {
        await withTestSerializer {
            setenv("KIMI_API_KEY", "test-key", 1)
            defer { unsetenv("KIMI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let settings = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
            let fetcher = KimiQuotaFetcher(
                openCode: store,
                claudeSettings: settings,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { req in
                let body = """
                {"limits":[{"window":{"duration":300,"timeUnit":"TIME_UNIT_MINUTE"}}],
                 "usages":{"limit_5h":{"used_ratio":0.0,"reset_time":"2026-10-14T08:43:27Z"},
                           "limit_month_total":{"used_ratio":0.0935,"reset_time":"2026-11-13T00:00:00Z"}}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 0.0)
        }
    }

    @Test func kimiFallsBackToClaudeSettingsOn401() async throws {
        try await withTestSerializer {
            unsetenv("MOONSHOT_API_KEY")
            unsetenv("KIMI_API_KEY")
            let auth = try tempFile(containing: """
            {"kimi-for-coding":{"type":"api","key":"stale-key"}}
            """, prefix: "opencode-auth")
            let settings = try tempFile(containing: """
            {"env":{"ANTHROPIC_BASE_URL":"https://api.kimi.com/anthropic","ANTHROPIC_AUTH_TOKEN":"fresh-key"}}
            """, prefix: "claude-settings")

            let fetcher = KimiQuotaFetcher(
                openCode: OpenCodeAuthStore(path: auth),
                claudeSettings: ClaudeCodeSettingsStore(path: settings),
                apiClient: APIClient(session: makeStubbedSession())
            )
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                if callCount == 1 {
                    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer stale-key")
                    let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                    return (Data(), resp)
                }
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer fresh-key")
                let body = """
                {"usages":{"limit_5h":{"used_ratio":0.5,"reset_time":"2026-10-14T08:43:27Z"}}}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(callCount == 2)
        }
    }

    // An Anthropic-bound token must never be sent to the Kimi endpoint.
    @Test func kimiSkipsClaudeTokenWhenBaseURLIsAnthropic() async throws {
        try await withTestSerializer {
            unsetenv("MOONSHOT_API_KEY")
            unsetenv("KIMI_API_KEY")
            let auth = try tempFile(containing: """
            {"kimi-for-coding":{"type":"api","key":"stale-key"}}
            """, prefix: "opencode-auth")
            let settings = try tempFile(containing: """
            {"env":{"ANTHROPIC_BASE_URL":"https://api.anthropic.com","ANTHROPIC_AUTH_TOKEN":"anthropic-token"}}
            """, prefix: "claude-settings")

            let fetcher = KimiQuotaFetcher(
                openCode: OpenCodeAuthStore(path: auth),
                claudeSettings: ClaudeCodeSettingsStore(path: settings),
                apiClient: APIClient(session: makeStubbedSession())
            )
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer stale-key")
                let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
            #expect(callCount == 1)
        }
    }

    @Test func kimiNoCredentialsReturnsNotFound() async {
        await withTestSerializer {
            unsetenv("MOONSHOT_API_KEY")
            unsetenv("KIMI_API_KEY")
            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let settings = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
            let fetcher = KimiQuotaFetcher(
                openCode: store,
                claudeSettings: settings,
                apiClient: APIClient(session: makeStubbedSession())
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func kimiHTTP401ReturnsExpired() async throws {
        await withTestSerializer {
            setenv("KIMI_API_KEY", "test-key", 1)
            defer { unsetenv("KIMI_API_KEY") }

            let store = OpenCodeAuthStore(path: URL(fileURLWithPath: "/nonexistent/opencode/auth.json"))
            let settings = ClaudeCodeSettingsStore(path: URL(fileURLWithPath: "/nonexistent/claude/settings.json"))
            let fetcher = KimiQuotaFetcher(
                openCode: store,
                claudeSettings: settings,
                apiClient: APIClient(session: makeStubbedSession())
            )
            MockURLProtocol.handler = { _ in
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
        }
    }

    // MARK: - MiniMax

    @Test func minimaxParsesGeneralModelAndSkipsVideo() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":[
                  {"model_name":"general","current_interval_remaining_percent":23.0,"current_weekly_status":1,"current_weekly_remaining_percent":72.0,"end_time":1718500000000,"weekly_end_time":1718900000000},
                  {"model_name":"video","current_interval_remaining_percent":10.0,"current_weekly_status":1,"current_weekly_remaining_percent":20.0,"end_time":1718500000000,"weekly_end_time":1718900000000}
                ]}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 77.0)
            #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
            #expect(quota.tiers[1].utilization == 28.0)
        }
    }

    @Test func minimaxNullModelRemainsReturnsEmpty() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":null}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.isEmpty)
        }
    }

    @Test func minimaxMissingModelRemainsKey() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"unrelated":{}}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.isEmpty)
        }
    }

    @Test func minimaxWeeklyStatusThreeSkipsWeeklyTier() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":[
                  {"model_name":"general","current_interval_remaining_percent":50.0,"current_weekly_status":3,"current_weekly_remaining_percent":72.0,"end_time":1718500000000}
                ]}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.tiers.count == 1)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
        }
    }

    @Test func minimaxWeeklyStatusOneButNullRemaining() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":[
                  {"model_name":"general","current_interval_remaining_percent":50.0,"current_weekly_status":1,"weekly_end_time":1718900000000}
                ]}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.tiers.count == 1)
        }
    }

    @Test func minimaxWeeklyStatusTwoSkipsWeeklyTier() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":[
                  {"model_name":"general","current_interval_remaining_percent":50.0,"current_weekly_status":2,"current_weekly_remaining_percent":72.0,"end_time":1718500000000}
                ]}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.tiers.count == 1)
        }
    }

    @Test func minimaxEmptyModelRemainsArray() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let body = """
                {"model_remains":[]}
                """
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.isEmpty)
        }
    }

    @Test func minimaxNoAPIKeyReturnsNotFound() async {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { nil }
            )
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func minimaxHTTP401ReturnsExpired() async throws {
        await withTestSerializer {
            let fetcher = MiniMaxQuotaFetcher(
                apiClient: APIClient(session: makeStubbedSession()),
                env: { "test-key" }
            )
            MockURLProtocol.handler = { _ in
                let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
        }
    }

    // MARK: - OpenCode

    // All OpenCode tests run against isolated credential stores — the default
    // stores would otherwise read the real user config.
    private func makeOpenCodeFetcher(
        auth: URL = URL(fileURLWithPath: "/nonexistent/opencode/auth.json"),
        settings: URL = URL(fileURLWithPath: "/nonexistent/claude/settings.json")
    ) -> OpenCodeQuotaFetcher {
        OpenCodeQuotaFetcher(
            openCode: OpenCodeAuthStore(path: auth),
            claudeSettings: ClaudeCodeSettingsStore(path: settings),
            apiClient: APIClient(session: makeStubbedSession())
        )
    }

    private static let threeWindowBody = """
    {"usage":{"rolling":{"status":"ok","percent":25,"resetsAt":"2026-11-09T18:00:00.000Z"},
               "weekly":{"status":"ok","percent":40,"resetsAt":"2026-11-12T00:00:00.000Z"},
               "monthly":{"status":"ok","percent":15,"resetsAt":"2026-11-30T00:00:00.000Z"}}}
    """

    private static func okResponse(_ body: String, for req: URLRequest) -> (Data, HTTPURLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    // Fixture mirrors the live /zen/go/v1/usage response: per-window percent
    // integers and toISOString() resetsAt (fractional seconds always present).
    // The auth.json key must win over settings and process environment keys.
    @Test func openCodeParsesThreeWindows() async throws {
        try await withTestSerializer {
            setenv("OPENCODE_API_KEY", "env-key", 1)
            defer { unsetenv("OPENCODE_API_KEY") }

            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"file-key"}}
            """, prefix: "opencode-auth")
            let settings = try tempFile(containing: """
            {"env":{"OPENCODE_API_KEY":"settings-key"}}
            """, prefix: "claude-settings")
            let fetcher = makeOpenCodeFetcher(auth: auth, settings: settings)
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer file-key")
                return Self.okResponse(Self.threeWindowBody, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 3)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[0].utilization == 25.0)
            #expect(quota.tiers[0].resetsAt != nil)
            #expect(quota.tiers[1].name == QuotaTier.weeklyLimit)
            #expect(quota.tiers[1].utilization == 40.0)
            #expect(quota.tiers[1].resetsAt != nil)
            #expect(quota.tiers[2].name == QuotaTier.monthlyLimit)
            #expect(quota.tiers[2].utilization == 15.0)
            #expect(quota.tiers[2].resetsAt != nil)
        }
    }

    @Test func openCodeReadsClaudeSettingsKey() async throws {
        try await withTestSerializer {
            setenv("OPENCODE_API_KEY", "env-key", 1)
            defer { unsetenv("OPENCODE_API_KEY") }
            let settings = try tempFile(containing: """
            {"env":{"ANTHROPIC_BASE_URL":"https://opencode.ai/zen/go","ANTHROPIC_API_KEY":"settings-key"}}
            """, prefix: "claude-settings")
            let fetcher = makeOpenCodeFetcher(settings: settings)
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer settings-key")
                return Self.okResponse(Self.threeWindowBody, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
        }
    }

    // A stale entry in an earlier source must not mask a valid key further down.
    @Test(arguments: [401, 403])
    func openCodeStaleKeyFallsThroughOnAuthFailure(status: Int) async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"stale-key"}}
            """, prefix: "opencode-auth")
            let settings = try tempFile(containing: """
            {"env":{"ANTHROPIC_BASE_URL":"https://opencode.ai/zen/go","ANTHROPIC_API_KEY":"fresh-key"}}
            """, prefix: "claude-settings")
            let fetcher = makeOpenCodeFetcher(auth: auth, settings: settings)
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                if callCount == 1 {
                    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer stale-key")
                    let resp = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                    return (Data(), resp)
                }
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer fresh-key")
                return Self.okResponse(Self.threeWindowBody, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(callCount == 2)
        }
    }

    @Test func openCodeReadsEnvironmentKeyWithoutCredentialFiles() async {
        await withTestSerializer {
            setenv("OPENCODE_API_KEY", "env-key", 1)
            defer { unsetenv("OPENCODE_API_KEY") }
            let fetcher = makeOpenCodeFetcher()
            MockURLProtocol.handler = { req in
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer env-key")
                return Self.okResponse(Self.threeWindowBody, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
        }
    }

    @Test func openCodeDoesNotRetryDuplicateKeysAcrossSources() async throws {
        try await withTestSerializer {
            setenv("OPENCODE_API_KEY", "same-key", 1)
            defer { unsetenv("OPENCODE_API_KEY") }
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"same-key"}}
            """, prefix: "opencode-auth")
            let settings = try tempFile(containing: """
            {"env":{"OPENCODE_API_KEY":"same-key"}}
            """, prefix: "claude-settings")
            let fetcher = makeOpenCodeFetcher(auth: auth, settings: settings)
            var callCount = 0
            MockURLProtocol.handler = { req in
                callCount += 1
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer same-key")
                let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(quota.credentialStatus == .expired)
            #expect(callCount == 1)
        }
    }

    @Test func openCodeNoCredentialsReturnsNotFound() async {
        await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let quota = await makeOpenCodeFetcher().fetch()
            #expect(quota.credentialStatus == .notFound)
        }
    }

    @Test func openCodeHTTP401IsExpired() async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"revoked-key"}}
            """, prefix: "opencode-auth")
            let fetcher = makeOpenCodeFetcher(auth: auth)
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .expired)
            #expect(!quota.success)
        }
    }

    // 403 = valid key on a workspace without a Go subscription (e.g. a Zen
    // pay-as-you-go key) — must not read as an auth failure.
    @Test func openCodeHTTP403ReportsNoSubscription() async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"zen-only-key"}}
            """, prefix: "opencode-auth")
            let fetcher = makeOpenCodeFetcher(auth: auth)
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }
            let quota = await fetcher.fetch()
            #expect(quota.credentialStatus == .valid)
            #expect(!quota.success)
            #expect(quota.credentialMessage?.contains("no OpenCode Go subscription") == true)
        }
    }

    // At percent 0 the upstream resetsAt is a now+window placeholder — the
    // tier survives but the countdown anchor is dropped.
    @Test func openCodeZeroPercentDropsPlaceholderReset() async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"file-key"}}
            """, prefix: "opencode-auth")
            let fetcher = makeOpenCodeFetcher(auth: auth)
            MockURLProtocol.handler = { req in
                let body = """
                {"usage":{"rolling":{"status":"ok","percent":0,"resetsAt":"2026-11-09T18:00:00.000Z"},
                           "monthly":{"status":"ok","percent":15,"resetsAt":"2026-11-30T00:00:00.000Z"}}}
                """
                return Self.okResponse(body, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].utilization == 0.0)
            #expect(quota.tiers[0].resetsAt == nil)
            #expect(quota.tiers[1].resetsAt != nil)
        }
    }

    // An unparsable window is skipped; the rest still surface.
    @Test func openCodeSkipsUnparsableWindow() async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"file-key"}}
            """, prefix: "opencode-auth")
            let fetcher = makeOpenCodeFetcher(auth: auth)
            MockURLProtocol.handler = { req in
                let body = """
                {"usage":{"rolling":{"status":"ok","percent":25,"resetsAt":"2026-11-09T18:00:00.000Z"},
                           "weekly":{"status":"ok"},
                           "monthly":{"status":"ok","percent":15,"resetsAt":"2026-11-30T00:00:00.000Z"}}}
                """
                return Self.okResponse(body, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(quota.success)
            #expect(quota.tiers.count == 2)
            #expect(quota.tiers[0].name == QuotaTier.fiveHour)
            #expect(quota.tiers[1].name == QuotaTier.monthlyLimit)
        }
    }

    // The endpoint is undocumented and already reshaped once — a body without
    // recognizable windows must report an error, not an empty success.
    @Test func openCodeUnknownShapeReportsError() async throws {
        try await withTestSerializer {
            unsetenv("OPENCODE_API_KEY")
            let auth = try tempFile(containing: """
            {"opencode":{"type":"api","key":"file-key"}}
            """, prefix: "opencode-auth")
            let fetcher = makeOpenCodeFetcher(auth: auth)
            MockURLProtocol.handler = { req in
                let body = """
                {"rollingUsage":42,"usagePercent":13}
                """
                return Self.okResponse(body, for: req)
            }
            let quota = await fetcher.fetch()
            #expect(!quota.success)
            #expect(quota.credentialMessage == "Unexpected usage response shape")
        }
    }
}

// Build a minimal unsigned JWT with base64URL-encoded payload. Signature is
// a placeholder — tu's decoder never verifies it.
private func makeJWT(payload: [String: Any]) -> String {
    let headerJson = "{\"alg\":\"HS256\",\"typ\":\"JWT\"}"
    // Hardcoded dictionary input can't fail serialization; fall back to empty to satisfy swiftlint.
    let payloadData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
    func b64Url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    return "\(b64Url(Data(headerJson.utf8))).\(b64Url(payloadData)).signature"
}
