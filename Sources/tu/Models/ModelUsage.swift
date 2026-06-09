import Foundation

struct ModelUsage: Sendable {
    let model: String
    let totalTokens: Int

    private static let tiers: Set<String> = ["sonnet", "opus", "haiku"]

    var friendlyName: String { ModelUsage.friendlyName(model) }

    static func friendlyName(_ raw: String) -> String {
        if raw.isEmpty || raw == "unknown" { return "Unknown" }

        let name = raw.replacingOccurrences(of: "-\\d{8}$", with: "", options: .regularExpression)

        // Claude models — two formats:
        // New: claude-{tier}-{version}       e.g. claude-sonnet-4-20250514
        // Old: claude-{major}-{minor}-{tier}  e.g. claude-3-5-sonnet-20241022
        if name.hasPrefix("claude-") {
            let parts = name.dropFirst("claude-".count).components(separatedBy: "-")
            if let tierIdx = parts.firstIndex(where: { tiers.contains($0) }) {
                let tier = parts[tierIdx].capitalized
                if tierIdx == 0 {
                    // New format: version comes after tier
                    let version = parts[(tierIdx + 1)...].joined(separator: ".")
                    return version.isEmpty ? tier : "\(tier) \(version)"
                } else {
                    // Old format: version comes before tier
                    let version = parts[..<tierIdx].joined(separator: ".")
                    return version.isEmpty ? tier : "\(tier) \(version)"
                }
            }
            return name.dropFirst("claude-".count).capitalized
        }

        // GPT models: gpt-4.1, gpt-4o-mini
        if name.hasPrefix("gpt-") {
            let rest = name.dropFirst("gpt-".count)
            return "GPT-" + rest.replacingOccurrences(of: "-mini", with: " Mini")
        }

        // OpenAI o-series: o3, o3-mini, o4-mini
        if name.hasPrefix("o3") || name.hasPrefix("o4") {
            return name.replacingOccurrences(of: "-mini", with: " Mini")
        }

        return name
    }
}
