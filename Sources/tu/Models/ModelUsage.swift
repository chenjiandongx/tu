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
        var current = name
        while true {
            let (next, didMatch) = applyFirst(current)
            guard didMatch, current.contains(next), next != current else { return next }
            current = next
        }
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
        return (name.split(separator: "-").map { formatGroup(String($0)) }.joined(separator: "-"), false)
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
        let parts = value.split(separator: "-").map(String.init)
        let merged = mergeAdjacentNumerics(parts)
        return merged.map { word in
            word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: "-")
    }

    private func mergeAdjacentNumerics(_ parts: [String]) -> [String] {
        var result: [String] = []
        var i = 0
        while i < parts.count {
            if parts[i].allSatisfy({ $0.isNumber }) {
                var numerics = [parts[i]]
                while i + 1 < parts.count && parts[i + 1].allSatisfy({ $0.isNumber }) {
                    i += 1
                    numerics.append(parts[i])
                }
                result.append(numerics.joined(separator: "."))
            } else {
                result.append(parts[i])
            }
            i += 1
        }
        return result
    }

    private static func compile(_ rules: [ModelNameRule]) -> [CompiledRule] {
        rules.compactMap { rule in
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: .caseInsensitive) else { return nil }
            return CompiledRule(regex: regex, template: rule.template)
        }
    }

    private static let defaults: [ModelNameRule] = [
        ModelNameRule(pattern: "^[a-zA-Z0-9_-]+/(.+)$", template: "{{1}}"),
        ModelNameRule(pattern: "^claude-(sonnet|opus|haiku)-(.+)$", template: "{1}-{2}"),
        ModelNameRule(pattern: "^claude-(.+)-(sonnet|opus|haiku)$", template: "{2}-{1}"),
        ModelNameRule(pattern: "^gpt-(.+)$", template: "GPT-{1}"),
        ModelNameRule(pattern: "^deepseek-(.+)$", template: "DeepSeek-{1}"),
        ModelNameRule(pattern: "^gemini-(.+)$", template: "Gemini-{1}"),
        ModelNameRule(pattern: "^glm-(.+)$", template: "GLM-{1}"),
        ModelNameRule(pattern: "^grok-(.+)$", template: "Grok-{1}"),
        ModelNameRule(pattern: "^kimi-(.+)$", template: "Kimi-{1}"),
        ModelNameRule(pattern: "^minimax-(.+)$", template: "MiniMax-{1}"),
        ModelNameRule(pattern: "^step-(.+)$", template: "Step-{1}"),
        ModelNameRule(pattern: "^mimo-(.+)$", template: "MiMo-{1}"),
        ModelNameRule(pattern: "^doubao-(.+)$", template: "Doubao-{1}"),
        ModelNameRule(pattern: "^ark-code-(.+)$", template: "Ark-Code-{1}"),
        ModelNameRule(pattern: "^qianfan-(.+)$", template: "Qianfan-{1}"),
        ModelNameRule(pattern: "^ling-(.+)$", template: "Ling-{1}"),
        ModelNameRule(pattern: "^longcat-(.+)$", template: "LongCat-{1}"),
        ModelNameRule(pattern: "^kat-coder-(.+)$", template: "KAT-Coder-{1}"),
        ModelNameRule(pattern: "^qwen-(.+)$", template: "Qwen-{1}"),
        ModelNameRule(pattern: "^o([34])-mini$", template: "o{1}-Mini"),
        ModelNameRule(pattern: "^o([34])$", template: "o{1}")
    ]
}
