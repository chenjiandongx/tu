import Foundation
import Testing
@testable import tu

// Tests touch process-global state (MockURLProtocol.handler static,
// PricingEngine.shared singleton). @Suite(.serialized) keeps tests within
// this suite sequential; withTestSerializer gates across suites that share
// the same global state.
@Suite(.serialized)
struct PricingSyncerTests {
    @Test func refreshFetchesPersistsAndReloads() async throws {
        try await withTestSerializer {
            let store = try makeIsolatedStore()
            let fixture = """
            {"data": [
                {"id": "anthropic/claude-sonnet-4", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}},
                {"id": "openai/gpt-4.1", "pricing": {"prompt": "2", "completion": "8", "input_cache_write": "0", "input_cache_read": "0"}},
                {"id": "zero-pricing/should-be-skipped", "pricing": {"prompt": "0", "completion": "0"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store)
            let date = try await syncer.refresh()
            #expect(date != nil)
            #expect(date! <= Date())

            // File written with expected keys (normalized — no provider prefix).
            let loaded = store.load()
            #expect(loaded != nil)
            #expect(loaded?["claude-sonnet-4"]?.input == 3)
            #expect(loaded?["claude-sonnet-4"]?.output == 15)
            #expect(loaded?["gpt-4.1"]?.input == 2)
            #expect(loaded?["should-be-skipped"] == nil)

            // PricingEngine.shared was reloaded with the same data.
            #expect(engine.pricing(for: "claude-sonnet-4")?.input == 3)
        }
    }

    @Test func refreshThrowsOnNon200() async throws {
        try await withTestSerializer {
            let store = try makeIsolatedStore()
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store)
            do {
                _ = try await syncer.refresh()
                Issue.record("expected PricingError")
            } catch let err as PricingError {
                #expect(err == .nonOKStatus(503))
            } catch {
                Issue.record("wrong error: \(error)")
            }
            #expect(store.load() == nil)
        }
    }

    @Test func refreshThrowsOnEmptyResultAndLeavesTableUntouched() async throws {
        try await withTestSerializer {
            let store = try makeIsolatedStore()
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(#"{"data": []}"#.utf8), resp)
            }

            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }
            engine.reload(["fixture-model": ModelPricing(input: 3, output: 15, cacheCreation: 0, cacheRead: 0)])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store)
            do {
                _ = try await syncer.refresh()
                Issue.record("expected PricingError.emptyResult")
            } catch let err as PricingError {
                #expect(err == .emptyResult)
            } catch {
                Issue.record("wrong error: \(error)")
            }
            // In-memory table untouched.
            #expect(engine.pricing(for: "fixture-model")?.input == 3)
            // File not written either.
            #expect(store.load() == nil)
        }
    }

    @Test func refreshReturnsNilWhenTableUnchanged() async throws {
        try await withTestSerializer {
            let store = try makeIsolatedStore()
            let fixture = """
            {"data": [
                {"id": "anthropic/claude-sonnet-4", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }
            // Ensure first refresh sees a different state — clear the table.
            engine.reload([:])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store)
            // First call: state is empty, fixture differs → full save+reload.
            let first = try await syncer.refresh()
            #expect(first != nil)
            // Second call: state now matches fixture → short-circuit.
            let second = try await syncer.refresh()
            #expect(second == nil)
        }
    }

    @Test func refreshHandlesConcurrentCallsWithoutCorruption() async throws {
        try await withTestSerializer {
            let store = try makeIsolatedStore()
            let fixture = """
            {"data": [
                {"id": "anthropic/claude-sonnet-4", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "0", "input_cache_read": "0"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let engine = PricingEngine.shared
            let original = PricingEngine.loadBundled()
            defer { engine.reload(original) }
            engine.reload([:])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store)
            // Actor isolation serializes the post-fetch state mutation; both
            // tasks may pass the matches() check (the await between matches
            // and reload allows reentrancy), but the benign end state is the
            // same — disk and memory both reflect the fixture.
            async let first = syncer.refresh()
            async let second = syncer.refresh()
            _ = try await (first, second)

            #expect(engine.pricing(for: "claude-sonnet-4")?.input == 3)
            #expect(store.load()?["claude-sonnet-4"]?.input == 3)
        }
    }

    private func makeIsolatedStore() throws -> PricingStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pricing-syncer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return PricingStore(url: dir.appendingPathComponent("pricing.json"))
    }
}
