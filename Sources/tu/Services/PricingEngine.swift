import Foundation

struct ModelPricing: Codable, Sendable {
    let input: Double
    let output: Double
    let cacheCreation: Double
    let cacheRead: Double
}

final class PricingEngine: @unchecked Sendable {
    static let shared = PricingEngine()

    private let lookup: [String: ModelPricing]

    private init() {
        let url = Bundle.module.url(forResource: "Pricing", withExtension: "json")
            ?? Bundle.main.url(forResource: "Pricing", withExtension: "json")

        var table: [String: ModelPricing] = [:]
        if let url, let data = try? Data(contentsOf: url),
           let entries = try? JSONDecoder().decode([String: ModelPricing].self, from: data) {
            for (key, pricing) in entries {
                table[key.lowercased()] = pricing
            }
        }
        lookup = table
    }

    // Collapses variant strings (prefix/-YYYYMMDD/-latest) to one pricing key.
    // Idempotent — CacheStore+Writes pre-normalizes too, which is safe.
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
