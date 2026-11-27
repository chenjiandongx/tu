import Foundation
import Testing
@testable import tu

private func tempPricingURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("tu-pricing-\(UUID().uuidString).json")
}

@Test func testPricingStoreLoadReturnsNilForMissingFile() {
    let store = PricingStore(url: tempPricingURL())
    #expect(store.load() == nil)
}

@Test func testPricingStoreLoadReturnsNilForCorruptJSON() throws {
    let url = tempPricingURL()
    try Data("not valid json".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let store = PricingStore(url: url)
    #expect(store.load() == nil)
}

@Test func testPricingStoreLoadAliasesReturnsNilForMissingFile() {
    let store = PricingStore(url: tempPricingURL(), aliasesURL: tempPricingURL())
    #expect(store.loadAliases() == nil)
}

@Test func testPricingStoreLoadAliasesReturnsNilForCorruptJSON() throws {
    let url = tempPricingURL()
    try Data("not valid json".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let store = PricingStore(url: tempPricingURL(), aliasesURL: url)
    #expect(store.loadAliases() == nil)
}

@Test func testPricingStoreLoadAliasesDecodesMap() throws {
    let url = tempPricingURL()
    try Data(#"{"k3": "kimi-k3"}"#.utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let store = PricingStore(url: tempPricingURL(), aliasesURL: url)
    #expect(store.loadAliases() == ["k3": "kimi-k3"])
}

@Test func testPricingStoreSaveThenLoadRoundTrip() async throws {
    let url = tempPricingURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let store = PricingStore(url: url)
    let table: [String: ModelPricing] = [
        "claude-3-opus": ModelPricing(input: 0.000015, output: 0.000075, cacheCreation: 0.00001875, cacheRead: 0.0000015)
    ]
    try await store.save(table)

    let loaded = store.load()
    #expect(loaded != nil)
    let recovered = loaded?["claude-3-opus"]
    #expect(recovered != nil)
    #expect(recovered?.input == 0.000015)
    #expect(recovered?.output == 0.000075)
}

@Test func testPricingStoreLastModifiedReflectsWrite() async throws {
    let url = tempPricingURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let store = PricingStore(url: url)
    #expect(store.lastModified == nil)

    try await store.save(["gpt-4": ModelPricing(input: 0, output: 0, cacheCreation: 0, cacheRead: 0)])
    #expect(store.lastModified != nil)
}

@Test func testPricingStoreSaveCreatesParentDirectory() async throws {
    // The temp dir + a non-existent subdirectory: save() must create the parent.
    let baseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("tu-pricing-parent-\(UUID().uuidString)", isDirectory: true)
    let url = baseURL.appendingPathComponent("nested/pricing.json")
    defer { try? FileManager.default.removeItem(at: baseURL) }

    let store = PricingStore(url: url)
    try await store.save(["gpt-4": ModelPricing(input: 0, output: 0, cacheCreation: 0, cacheRead: 0)])

    #expect(FileManager.default.fileExists(atPath: url.path))
    #expect(store.load() != nil)
}

@Test(arguments: [false, true])
func testEngineFallsBackToBundledCatalogWhenLocalTableIsUnavailable(corrupt: Bool) throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("pricing.json")
    if corrupt { try Data("invalid".utf8).write(to: url) }
    let engine = PricingEngine(store: PricingStore(url: url, aliasesURL: dir.appendingPathComponent("aliases.json")))
    #expect(engine.matches(PricingEngine.loadBundled()))
}

@Test func testEngineLocalTableOverridesRatesAndKeepsBundledOnlyModels() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = PricingStore(url: dir.appendingPathComponent("pricing.json"), aliasesURL: dir.appendingPathComponent("aliases.json"))
    let rate = ModelPricing(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
    try await store.save(["fixture-model": rate])
    let engine = PricingEngine(store: store)
    let bundledKey = try #require(PricingEngine.loadBundled().keys.sorted().first)
    #expect(engine.pricing(for: "fixture-model") == rate)
    #expect(engine.pricing(for: bundledKey) != nil)
    engine.reload(PricingEngine.loadBundled())
    #expect(engine.pricing(for: bundledKey) != nil)
    #expect(engine.pricing(for: "fixture-model") == nil)
}

@Test func testEngineLocalAliasesOverridePerKeyAndRetainBundledAliases() async throws {
    let dir = makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let aliasURL = dir.appendingPathComponent("aliases.json")
    let store = PricingStore(url: dir.appendingPathComponent("pricing.json"), aliasesURL: aliasURL)
    let aliases = PricingEngine.loadBundledAliases()
    let bundled = PricingEngine.loadBundled()
    let overridden = try #require(aliases.keys.sorted().first { bundled[PricingEngine.normalize($0)] == nil })
    let overrideRate = ModelPricing(input: 99, output: 98, cacheCreation: 97, cacheRead: 96)
    var catalog = PricingEngine.loadBundled().filter { PricingEngine.normalize($0.key) != PricingEngine.normalize(overridden) }
    catalog["fixture-target"] = overrideRate
    try await store.save(catalog)
    try JSONEncoder().encode([overridden: "fixture-target"]).write(to: aliasURL)
    let engine = PricingEngine(store: store)
    #expect(engine.pricing(for: overridden) == overrideRate)
    for (alias, target) in aliases where alias != overridden {
        #expect(engine.pricing(for: alias) == (catalog[PricingEngine.normalize(alias)] ?? engine.pricing(for: target)))
    }
}
