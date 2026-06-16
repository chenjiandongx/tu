import Foundation

enum APIKeyResolver {
    // OpenCode auth.json first, then env vars. Env vars on macOS GUI apps do
    // not inherit login-shell exports (must use `launchctl setenv`); the file
    // path is preferred wherever available.
    static func resolve(
        openCode: OpenCodeAuthStore,
        providerID: String?,
        envVars: [String]
    ) -> String? {
        if let id = providerID, let key = openCode.key(for: id), !key.isEmpty {
            return key
        }
        let env = ProcessInfo.processInfo.environment
        for name in envVars {
            if let value = env[name], !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
