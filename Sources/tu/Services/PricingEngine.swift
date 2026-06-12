import Foundation

struct ModelPricing: Codable, Sendable {
    let input: Double
    let output: Double
    let cacheCreation: Double
    let cacheRead: Double
}

private struct PricingEntry: Codable {
    let aliases: [String]
    let pricing: ModelPricing
}

final class PricingEngine: @unchecked Sendable {
    static let shared = PricingEngine()

    private let lookup: [String: ModelPricing]

    private init() {
        let url = Bundle.module.url(forResource: "Pricing", withExtension: "json")
            ?? Bundle.main.url(forResource: "Pricing", withExtension: "json")

        var table: [String: ModelPricing] = [:]
        if let url, let data = try? Data(contentsOf: url),
           let entries = try? JSONDecoder().decode([String: PricingEntry].self, from: data) {
            for (canonical, entry) in entries {
                let key = canonical.lowercased()
                table[key] = entry.pricing
                for alias in entry.aliases {
                    table[alias.lowercased()] = entry.pricing
                }
            }
        }
        lookup = table
    }

    static func normalize(_ model: String) -> String {
        var name = model.lowercased()
        if let slash = name.lastIndex(of: "/") {
            name = String(name[name.index(after: slash)...])
        }
        name = name.replacingOccurrences(of: "-\\d{8}$", with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "-latest$", with: "", options: .regularExpression)
        return name
    }

    func pricing(for model: String) -> ModelPricing? {
        lookup[Self.normalize(model)]
    }

    func cost(input: Int, output: Int, cacheCreation: Int, cacheRead: Int, model: String) -> Double {
        guard let p = pricing(for: model) else { return 0 }
        return Double(input) * p.input
            + Double(output) * p.output
            + Double(cacheCreation) * p.cacheCreation
            + Double(cacheRead) * p.cacheRead
    }
}
