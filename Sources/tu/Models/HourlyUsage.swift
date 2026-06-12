import Foundation

struct HourlyUsage: Sendable, Identifiable {
    let hour: Int
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    let requestCount: Int
    var costUSD: Double = 0

    var id: Int { hour }

    var totalTokens: Int {
        inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
    }

    func value(for metric: Metric) -> Int {
        switch metric {
        case .totalTokens: totalTokens
        case .inputTokens: inputTokens
        case .outputTokens: outputTokens
        case .cacheTokens: cacheCreationTokens + cacheReadTokens
        case .sessionCount: 0
        case .requestCount: requestCount
        case .cost: Int(costUSD * 1_000_000)
        }
    }

    static func empty(hour: Int) -> HourlyUsage {
        HourlyUsage(hour: hour, inputTokens: 0, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0, requestCount: 0)
    }
}
