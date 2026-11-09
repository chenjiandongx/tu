import Foundation

enum CacheHitRate {
    // Prompt-cache hit rate: cache reads over cacheable prompt tokens. Cache
    // creation counts as a miss — it is the write that populates the cache.
    // Nil when there are no prompt tokens at all.
    static func compute(input: Int, cacheRead: Int, cacheCreation: Int) -> Double? {
        let promptTokens = input + cacheRead + cacheCreation
        guard promptTokens > 0 else { return nil }
        return Double(cacheRead) / Double(promptTokens)
    }
}
