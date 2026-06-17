import Foundation
import os

final class ClaudeQuotaFetcher: QuotaFetcher {
    let agent: QuotaAgent = .claudeCode

    private static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    private let credentialsPath: URL
    private let apiClient: APIClient
    private let keychainReader: @Sendable (String) -> String?

    private static let logger = Logger(subsystem: "com.tu.app", category: "ClaudeQuotaFetcher")

    init(
        credentialsPath: URL? = nil,
        apiClient: APIClient = APIClient(),
        keychainReader: @escaping @Sendable (String) -> String? = ClaudeQuotaFetcher.defaultKeychainReader
    ) {
        self.credentialsPath = credentialsPath ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/.credentials.json")
        self.apiClient = apiClient
        self.keychainReader = keychainReader
    }

    func fetch() async -> SubscriptionQuota {
        let creds = readCredentials()
        switch creds {
        case .notFound:
            return SubscriptionQuota(
                credentialStatus: .notFound, credentialMessage: nil, success: false,
                tiers: [], extraUsage: nil, error: nil, queriedAt: nil
            )
        case .parseError(let message):
            return SubscriptionQuota(
                credentialStatus: .parseError, credentialMessage: message, success: false,
                tiers: [], extraUsage: nil, error: nil, queriedAt: nil
            )
        case .expired(let message):
            // Skip the API call — expired token guarantees 401 anyway.
            return SubscriptionQuota(
                credentialStatus: .expired, credentialMessage: message, success: false,
                tiers: [], extraUsage: nil, error: nil, queriedAt: Date()
            )
        case .valid(let token):
            return await queryUsage(token: token)
        }
    }

    // MARK: - Credentials

    private enum Credential {
        case notFound
        case parseError(String)
        case expired(String)
        case valid(String)
    }

    private func readCredentials() -> Credential {
        // 1. Keychain (service: "Claude Code-credentials").
        if let keychain = keychainReader("Claude Code-credentials"),
           !keychain.isEmpty {
            return parse(jsonString: keychain)
        }
        // 2. Fallback to file.
        guard let data = try? Data(contentsOf: credentialsPath),
              let json = String(data: data, encoding: .utf8)
        else { return .notFound }
        return parse(jsonString: json)
    }

    private func parse(jsonString: String) -> Credential {
        guard let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .parseError("Failed to parse Claude credentials JSON") }

        let oauth = (root["claudeAiOauth"] as? [String: Any])
            ?? (root["claude.ai_oauth"] as? [String: Any])

        guard let oauth else { return .parseError("Missing OAuth credentials") }

        guard let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return .parseError("accessToken is empty or missing") }

        if let expiresAt = oauth["expiresAt"], isExpired(expiresAt) {
            return .expired("Token expired, re-login via Claude CLI")
        }
        return .valid(token)
    }

    // Accepts three shapes: Number (unix seconds or millis), ISO 8601 string,
    // or `%Y-%m-%dT%H:%M:%S%.f`. Missing/unparseable → not expired.
    private func isExpired(_ value: Any) -> Bool {
        let now = Date()
        if let n = value as? NSNumber {
            let secs = n.doubleValue
            let asSeconds = secs > 1e12 ? secs / 1000 : secs
            return Date(timeIntervalSince1970: asSeconds) < now
        }
        if let s = value as? String {
            let iso = ISO8601DateFormatter()
            if let d = iso.date(from: s) { return d < now }
            let alt = DateFormatter()
            alt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
            alt.locale = Locale(identifier: "en_US_POSIX")
            alt.timeZone = TimeZone(secondsFromGMT: 0)
            if let d = alt.date(from: s) { return d < now }
            let alt2 = DateFormatter()
            alt2.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            alt2.locale = Locale(identifier: "en_US_POSIX")
            alt2.timeZone = TimeZone(secondsFromGMT: 0)
            if let d = alt2.date(from: s) { return d < now }
            return false
        }
        return false
    }

    // MARK: - Usage query

    private func queryUsage(token: String) async -> SubscriptionQuota {
        let url = Self.endpoint
        let headers = [
            HTTPHeader.authorization: "Bearer \(token)",
            "anthropic-beta": "oauth-2025-04-20",
            HTTPHeader.accept: "application/json"
        ]

        do {
            let (data, http) = try await apiClient.get(url: url, headers: headers)
            return parseUsageResponse(data: data, status: http.statusCode)
        } catch {
            return Self.error(status: .valid, message: "Network error: \(error.localizedDescription)")
        }
    }

    private func parseUsageResponse(data: Data, status: Int) -> SubscriptionQuota {
        if status == 401 || status == 403 {
            return Self.error(
                status: .expired,
                message: "Authentication failed (HTTP \(status)). Re-login via Claude CLI."
            )
        }
        guard (200..<300).contains(status) else {
            // Status code only — don't surface response body, which can echo
            // request headers/tokens on auth-protected endpoints and reach UI
            // + crash logs via credentialMessage.
            return Self.error(status: .valid, message: "API error (HTTP \(status))")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(status: .valid, message: "Failed to parse API response")
        }

        var tiers: [QuotaTier] = []
        let knownNames = [
            QuotaTier.fiveHour,
            QuotaTier.sevenDay,
            QuotaTier.sevenDayOpus,
            QuotaTier.sevenDaySonnet
        ]
        let iso = ISO8601DateFormatter()
        for name in knownNames {
            if let window = root[name] as? [String: Any],
               let util = window["utilization"] as? Double {
                let reset = (window["resets_at"] as? String).flatMap { iso.date(from: $0) }
                tiers.append(QuotaTier(name: name, utilization: util, resetsAt: reset))
            }
        }

        var extraUsage: ExtraUsage?
        if let extra = root["extra_usage"] as? [String: Any] {
            extraUsage = ExtraUsage(
                isEnabled: extra["is_enabled"] as? Bool ?? false,
                monthlyLimit: extra["monthly_limit"] as? Double,
                usedCredits: extra["used_credits"] as? Double,
                utilization: extra["utilization"] as? Double,
                currency: extra["currency"] as? String
            )
        }

        return SubscriptionQuota(
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: tiers,
            extraUsage: extraUsage,
            error: nil,
            queriedAt: Date()
        )
    }

    private static func error(status: CredentialStatus, message: String) -> SubscriptionQuota {
        SubscriptionQuota(
            credentialStatus: status,
            credentialMessage: message,
            success: false,
            tiers: [],
            extraUsage: nil,
            error: nil,
            queriedAt: Date()
        )
    }

    static let defaultKeychainReader: @Sendable (String) -> String? = { service in
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        proc.arguments = ["find-generic-password", "-s", service, "-w"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        guard proc.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
