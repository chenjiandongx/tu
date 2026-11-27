import Foundation

enum PricingError: LocalizedError, Equatable {
    case emptyResult
    case conflictingIDs
    case nonOKStatus(Int)

    var errorDescription: String? {
        switch self {
        case .emptyResult:
            return "OpenRouter returned no usable pricing data"
        case .conflictingIDs:
            return "OpenRouter returned conflicting prices for the same model ID"
        case .nonOKStatus(let code):
            return "OpenRouter returned HTTP \(code)"
        }
    }
}

// OpenRouter → disk → PricingEngine.reload. refresh() is actor-isolated, so
// concurrent calls serialize naturally — no caller-side guard required.
actor PricingSyncer {
    static let shared = PricingSyncer()

    private static let endpoint = URL(string: "https://openrouter.ai/api/v1/models")!
    private let apiClient: APIClient
    private let store: PricingStore
    private let engine: PricingEngine

    init(apiClient: APIClient = APIClient(), store: PricingStore = .shared, engine: PricingEngine = .shared) {
        self.apiClient = apiClient
        self.store = store
        self.engine = engine
    }

    // Returns nil when OpenRouter returned byte-identical pricing (no disk
    // write, no in-memory reload). Throws on network/decode/empty/non-200.
    func refresh() async throws -> Date? {
        let (data, http) = try await apiClient.get(url: Self.endpoint, headers: [:])
        // APIClient.get only throws on non-HTTP responses, so a 404/5xx would
        // otherwise silently fail JSON decode. Guard the status explicitly.
        guard http.statusCode == 200 else {
            throw PricingError.nonOKStatus(http.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(OpenRouterResponse.self, from: data)
        let table = try Self.buildTable(from: decoded.data)
        // Schema drift or a transient empty 200 OK must NOT wipe the in-memory
        // table — guard before save/reload.
        guard !table.isEmpty else {
            throw PricingError.emptyResult
        }

        // Short-circuit when OpenRouter returned byte-identical pricing. Skips
        // disk write, in-memory reload, and (via the caller) cache invalidation.
        if engine.matches(table) { return nil }

        // Save before reload: if save throws, neither disk nor memory changed.
        try await store.save(table)
        engine.reload(table)
        return Date()
    }

    private struct OpenRouterResponse: Decodable {
        let data: [Model]
    }

    private struct Model: Decodable {
        let id: String
        let pricing: Pricing?
    }

    private struct Pricing: Decodable {
        let prompt: String?
        let completion: String?
        let inputCacheWrite: String?
        let inputCacheRead: String?
    }

    // Mirrors scripts/sync_pricing.py. Filter on positive input/output,
    // retain exact catalog identities and reject conflicting duplicate IDs.
    // Qualified/date variants must survive until ambiguity-aware resolution.
    private static func buildTable(from models: [Model]) throws -> [String: ModelPricing] {
        var entries: [(String, ModelPricing)] = []
        for m in models {
            guard let p = m.pricing,
                  let input = Double(p.prompt ?? ""),
                  let output = Double(p.completion ?? ""),
                  input > 0, output > 0
            else { continue }
            entries.append((m.id, ModelPricing(
                input: input,
                output: output,
                cacheCreation: Double(p.inputCacheWrite ?? "0") ?? 0,
                cacheRead: Double(p.inputCacheRead ?? "0") ?? 0
            )))
        }
        let table = PricingEngine.canonicalCatalog(entries)
        let keys = Set(entries.map { $0.0.lowercased() }.filter { !$0.isEmpty })
        guard table.count == keys.count else { throw PricingError.conflictingIDs }
        return table
    }
}
