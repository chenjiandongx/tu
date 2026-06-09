import Foundation

struct ModelUsage: Sendable {
    let model: String
    let totalTokens: Int

    var friendlyName: String { ModelUsage.friendlyName(model) }

    static func friendlyName(_ raw: String) -> String {
        if raw.isEmpty || raw == "unknown" { return "Unknown" }

        // Strip date suffix: -20250514
        let name = raw.replacingOccurrences(of: "-\\d{8}$", with: "", options: .regularExpression)

        // Claude models: claude-{family}-{version}
        if name.hasPrefix("claude-") {
            let rest = name.dropFirst("claude-".count)
            if let dash = rest.firstIndex(of: "-") {
                let family = String(rest[rest.startIndex..<dash]).capitalized
                let version = String(rest[rest.index(dash, offsetBy: 1)...]).replacingOccurrences(of: "-", with: ".")
                return "\(family) \(version)"
            }
            return String(rest).capitalized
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
