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
            let engine = PricingEngine(table: [:], fallback: ["bundled-only": ModelPricing(input: 7, output: 8, cacheCreation: 0, cacheRead: 0)])
            let fixture = """
            {"data": [
                {"id": "vendor/model-20260101", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}},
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

            // Persist exact catalog IDs so colliding providers remain distinguishable.
            let loaded = store.load()
            #expect(loaded != nil)
            #expect(loaded?["vendor/model-20260101"]?.input == 3)
            #expect(loaded?["vendor/model-20260101"]?.output == 15)
            #expect(loaded?["vendor/second-model"]?.input == 2)
            #expect(loaded?["zero-pricing/should-be-skipped"] == nil)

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
            let engine = PricingEngine(table: [:], fallback: ["bundled-only": ModelPricing(input: 7, output: 8, cacheCreation: 0, cacheRead: 0)])
            let fixture = """
            {"data": [
                {"id": "vendor/model-20260101", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "3.75", "input_cache_read": "0.3"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
            // First call: state is empty, fixture differs → full save+reload.
            let first = try await syncer.refresh()
            #expect(first != nil)
            // Second call: state now matches fixture → short-circuit.
            let second = try await syncer.refresh()
            #expect(second == nil)
            #expect(engine.pricing(for: "bundled-only")?.input == 7)
        }
    }

    @Test func refreshHandlesConcurrentCallsWithoutCorruption() async throws {
        try await withTestSerializer {
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let engine = PricingEngine(table: [:])
            let fixture = """
            {"data": [
                {"id": "vendor/model-20260101", "pricing": {"prompt": "3", "completion": "15", "input_cache_write": "0", "input_cache_read": "0"}}
            ]}
            """
            MockURLProtocol.handler = { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(fixture.utf8), resp)
            }

            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
            // Actor isolation serializes the post-fetch state mutation; both
            // tasks may pass the matches() check (the await between matches
            // and reload allows reentrancy), but the benign end state is the
            // same — disk and memory both reflect the fixture.
            async let first = syncer.refresh()
            async let second = syncer.refresh()
            _ = try await (first, second)

            #expect(engine.pricing(for: "model")?.input == 3)
            #expect(store.load()?["vendor/model-20260101"]?.input == 3)
        }
    }

    @Test func refreshRejectsConflictingDuplicatesWithoutChangingFallbackOrSavedState() async throws {
        try await withTestSerializer {
            let (dir, store) = try makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let prior = ModelPricing(input: 9, output: 10, cacheCreation: 0, cacheRead: 0)
            let engine = PricingEngine(table: ["prior": prior], fallback: ["vendor/conflict": prior])
            let fixture = """
            {"data": [
                {"id": "one/model-20260101", "pricing": {"prompt": "1", "completion": "2"}},
                {"id": "two/model-20260102", "pricing": {"prompt": "3", "completion": "4"}},
                {"id": "vendor/conflict", "pricing": {"prompt": "1", "completion": "2"}},
                {"id": "VENDOR/CONFLICT", "pricing": {"prompt": "3", "completion": "4"}}
            ]}
            """
            MockURLProtocol.handler = { request in
                (Data(fixture.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let syncer = PricingSyncer(apiClient: APIClient(session: makeStubbedSession()), store: store, engine: engine)
            do {
                _ = try await syncer.refresh()
                Issue.record("Expected conflicting catalog rejection")
            } catch let error as PricingError {
                #expect(error == .conflictingIDs)
            }
            #expect(store.load() == nil)
            #expect(engine.matches(["prior": prior]))
            #expect(engine.pricing(for: "vendor/conflict") == prior)
            #expect(engine.pricing(for: "one/model-20260101") == nil)
        }
    }

    private func makeIsolatedStore() throws -> (URL, PricingStore) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pricing-syncer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (dir, PricingStore(url: dir.appendingPathComponent("pricing.json"), aliasesURL: dir.appendingPathComponent("aliases.json")))
    }
}
