import Foundation

struct ModelUsage: Sendable {
    let model: String
    let totalTokens: Int

    var friendlyName: String { ModelUsage.friendlyName(model) }

    static func friendlyName(_ raw: String) -> String {
        if raw.isEmpty || raw == "unknown" { return "Unknown" }
        let name = raw.replacingOccurrences(of: "-\\d{8}$", with: "", options: .regularExpression)
        return Resolver.shared.resolve(name)
    }
}

// MARK: - Config-driven resolver

private struct ModelNameRule: Codable {
    let pattern: String
    let template: String
}

private final class Resolver: @unchecked Sendable {
    static let shared = Resolver()

    private struct CompiledRule {
        let regex: NSRegularExpression
        let template: String
    }

    private let rules: [CompiledRule]
    private let tiers: Set<String> = ["sonnet", "opus", "haiku"]

    init() {
        if let url = Bundle.main.url(forResource: "ModelNameRules", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([ModelNameRule].self, from: data) {
            rules = Self.compile(decoded)
        } else {
            rules = Self.compile(Self.defaults)
        }
    }

    func resolve(_ name: String) -> String {
        let (first, matchedRule) = applyFirst(name)
        guard matchedRule else { return first }
        // Only re-resolve if the result is a substring of the input (strip-prefix rule)
        guard name.contains(first), first != name else { return first }
        let (second, _) = applyFirst(first)
        return second
    }

    private func applyFirst(_ name: String) -> (String, Bool) {
        let fullRange = NSRange(name.startIndex..., in: name)
        for rule in rules {
            if let match = rule.regex.firstMatch(in: name, options: [], range: fullRange) {
                return (applyTemplate(rule.template, match: match, in: name), true)
            }
        }
        // Fallback: only split on dashes if the name hasn't been formatted yet (no spaces)
        guard !name.contains(" ") else { return (name, false) }
        return (name.split(separator: "-").map { formatGroup(String($0)) }.joined(separator: " "), false)
    }

    private func applyTemplate(_ template: String, match: NSTextCheckingResult, in input: String) -> String {
        var result = template
        for i in 1..<match.numberOfRanges {
            guard let range = Range(match.range(at: i), in: input) else { continue }
            let value = String(input[range])
            result = result.replacingOccurrences(of: "{{\(i)}}", with: value)
            result = result.replacingOccurrences(of: "{\(i)}", with: formatGroup(value))
        }
        return result
    }

    private func formatGroup(_ value: String) -> String {
        if tiers.contains(value) { return value.capitalized }
        if value.allSatisfy({ $0.isNumber || $0 == "-" }) && value.contains("-") {
            return value.replacingOccurrences(of: "-", with: ".")
        }
        return value.split(separator: "-").map { word in
            word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    private static func compile(_ rules: [ModelNameRule]) -> [CompiledRule] {
        rules.compactMap { rule in
            guard let regex = try? NSRegularExpression(pattern: rule.pattern) else { return nil }
            return CompiledRule(regex: regex, template: rule.template)
        }
    }

    private static let defaults: [ModelNameRule] = [
        ModelNameRule(pattern: "^[a-zA-Z0-9_-]+/(.+)$", template: "{{1}}"),
        ModelNameRule(pattern: "^claude-(sonnet|opus|haiku)-(.+)$", template: "{1} {2}"),
        ModelNameRule(pattern: "^claude-(.+)-(sonnet|opus|haiku)$", template: "{2} {1}"),
        ModelNameRule(pattern: "^gpt-(.+)$", template: "GPT-{1}"),
        ModelNameRule(pattern: "^deepseek-(.+)$", template: "DeepSeek {1}"),
        ModelNameRule(pattern: "^glm-(.+)$", template: "GLM-{1}"),
        ModelNameRule(pattern: "^o([34])-mini$", template: "o{1} Mini"),
        ModelNameRule(pattern: "^o([34])$", template: "o{1}")
    ]
}
