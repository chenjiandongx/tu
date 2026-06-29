import Foundation

struct UsageReceipt: Sendable {
    struct DateRange: Sendable {
        let start: String
        let end: String
    }

    struct ModelLine: Sendable {
        let modelName: String
        let normalizedModel: String
        let totalTokens: Int

        init(modelName: String, normalizedModel: String? = nil, totalTokens: Int) {
            self.modelName = modelName
            self.normalizedModel = normalizedModel ?? modelName
            self.totalTokens = totalTokens
        }
    }
    let generatedAt: Date
    let dateRange: DateRange?
    let models: [ModelLine]
    let inputTokens: Int
    let outputTokens: Int
    let cacheTokens: Int
    let totalTokens: Int
    let inputCost: Double
    let outputCost: Double
    let cacheCost: Double
    var totalCost: Double { inputCost + outputCost + cacheCost }
    let totalRequests: Int

    // Per-model cost breakdown isn't stored; approximate by token share.
    func costShare(for model: ModelLine) -> Double {
        guard totalTokens > 0 else { return 0 }
        return totalCost * Double(model.totalTokens) / Double(totalTokens)
    }
}
