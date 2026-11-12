import Foundation

struct ModelUsage: Sendable {
    let model: String
    let totalTokens: Int
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cacheCreationTokens: Int = 0
    var cacheReadTokens: Int = 0
    var costUSD: Double = 0
    // False when no pricing could be resolved — the UI shows a marker
    // instead of a misleading $0.00.
    var isPriced: Bool = true
    var requestCount: Int = 0

    var friendlyName: String { ModelUsage.friendlyName(model) }

    var cacheHitRate: Double? {
        CacheHitRate.compute(
            input: inputTokens, cacheRead: cacheReadTokens, cacheCreation: cacheCreationTokens
        )
    }

    // micro-USD for cost, matching Metric.value(for: DailyUsage) so metric
    // slicing stays on Int everywhere.
    func value(for metric: Metric) -> Int {
        switch metric {
        case .totalTokens: totalTokens
        case .requestCount: requestCount
        case .cost: Int(costUSD * 1_000_000)
        }
    }

    static func friendlyName(_ raw: String) -> String {
        if raw.isEmpty || raw == "unknown" { return "Unknown" }
        // Strips provider date suffix (e.g. -20250115) so model variants aggregate across days.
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
    private static let maxResolvePasses = 8 // safety bound; no observed rule chain exceeds 3 passes

    init() {
        let url = Bundle.module.url(forResource: "ModelNameRules", withExtension: "json")
            ?? Bundle.main.url(forResource: "ModelNameRules", withExtension: "json")
        if let url, let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([ModelNameRule].self, from: data) {
            rules = Self.compile(decoded)
        } else {
            rules = []
        }
    }

    func resolve(_ name: String) -> String {
        var current = name
        for _ in 0..<Self.maxResolvePasses {
            let (next, didMatch) = applyFirst(current)
            // Anti-cycle guard: stops when next ⊂ current (rule is collapsing, not
            // aliasing). Without it, X→Y / Y→X aliasing would loop forever.
            guard didMatch, current.contains(next), next != current else { return next }
            current = next
        }
        return current
    }

    private func applyFirst(_ name: String) -> (String, Bool) {
        let fullRange = NSRange(name.startIndex..., in: name)
        for rule in rules {
            if let match = rule.regex.firstMatch(in: name, options: [], range: fullRange) {
                return (applyTemplate(rule.template, match: match, in: name), true)
            }
        }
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
}
