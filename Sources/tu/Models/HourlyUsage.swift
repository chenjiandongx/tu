import Foundation

struct HourlyUsage: Sendable, Identifiable {
    let hour: Int
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int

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
        }
    }

    static func empty(hour: Int) -> HourlyUsage {
        HourlyUsage(hour: hour, inputTokens: 0, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0)
    }
}
