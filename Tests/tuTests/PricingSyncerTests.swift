import Foundation
import Testing
@testable import tu

// HTTP fixtures share MockURLProtocol.handler across suites; pricing instances
// and on-disk stores remain isolated per test.
@Suite(.serialized)
struct PricingSyncerTests {
    @Test func refreshFetchesPersistsAndReloads() async throws {
        try await withTestSerializer {
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            let fixture = """
            {"data": [
                {"id": "vendor/model", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}},
                {"id": "vendor/second-model", "pricing": {"prompt": "2", "completion": "8", "input_cache_write": "0", "input_cache_read": "0"}},
                {"id": "zero-pricing/should-be-skipped", "pricing": {"prompt": "0", "completion": "0"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
            let date = try await syncer.refresh()
            #expect(date != nil)
            #expect(date! <= Date())

            // File written with expected keys (normalized — no provider prefix).
            let loaded = store.load()
            #expect(loaded != nil)
            #expect(loaded?["model"]?.input == 3)
            #expect(loaded?["model"]?.output == 15)
            #expect(loaded?["second-model"]?.input == 2)
            #expect(loaded?["should-be-skipped"] == nil)

            // Successful sync must update the same engine used by cost readers.
            #expect(engine.pricing(for: "model")?.input == 3)
        }
    }

    @Test func refreshThrowsOnNon200() async throws {
        try await withTestSerializer {
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (Data(), resp)
            }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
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
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(#"{"data": []}"#.utf8), resp)
            }

            engine.reload(["fixture-model": ModelPricing(input: 3, output: 15, cacheCreation: 0, cacheRead: 0)])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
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
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            let fixture = """
            {"data": [
                {"id": "vendor/model", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            // Ensure first refresh sees a different state — clear the table.
            engine.reload([:])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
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
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            let fixture = """
            {"data": [
                {"id": "vendor/model", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "0", "input_cache_read": "0"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            engine.reload([:])

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
            // Actor isolation serializes the post-fetch state mutation; both
            // tasks may pass the matches() check (the await between matches
            // and reload allows reentrancy), but the benign end state is the
            // same — disk and memory both reflect the fixture.
            async let first = syncer.refresh()
            async let second = syncer.refresh()
            _ = try await (first, second)

            #expect(engine.pricing(for: "model")?.input == 3)
            #expect(store.load()?["model"]?.input == 3)
        }
    }

    private func makeIsolatedStore() throws -> (URL, PricingStore) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pricing-syncer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (dir, PricingStore(url: dir.appendingPathComponent("pricing.json"), aliasesURL: dir.appendingPathComponent("aliases.json")))
    }
}
