import Foundation

struct UsageReceipt: Sendable {
    struct ModelLine: Sendable {
        let modelName: String
        let totalTokens: Int
    }
    let generatedAt: Date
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
}
