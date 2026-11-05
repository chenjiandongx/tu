import Foundation
@testable import tu

// Swift Testing runs tests in parallel by default. The `handler` static is
// shared mutable state, so any suite using `MockURLProtocol` MUST be annotated
// `@Suite(.serialized)` to avoid racing on the handler.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Data, HTTPURLResponse))?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            fatalError("MockURLProtocol.handler not set")
        }
        let (data, response) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

func makeStubbedSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

func tempFile(containing json: String, prefix: String = "fixture") throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString).json")
    try json.data(using: .utf8)!.write(to: url)
    return url
}

// Cross-suite serialization for tests that touch process-global mutable
// state (MockURLProtocol.handler, PricingEngine.shared). Swift Testing's
// @Suite(.serialized) only serializes within a suite, so tests that touch
// this shared state route through AsyncTestGate. The gate is an actor but
// tracks its own waiter queue so it does NOT rely on the actor's "one
// method at a time" guarantee — which is reentrant across awaits. The
// waiter queue holds the lock across the test body's awaits.
actor AsyncTestGate {
    static let shared = AsyncTestGate()

    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        guard held else {
            held = true
            return
        }
        await withCheckedContinuation { c in
            waiters.append(c)
        }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()
            // Hand-off: lock stays held, new owner inherits it.
        } else {
            held = false
        }
    }
}

func withTestSerializer<T>(_ body: () async throws -> T) async rethrows -> T {
    await AsyncTestGate.shared.acquire()
    do {
        let result = try await body()
        await AsyncTestGate.shared.release()
        return result
    } catch {
        await AsyncTestGate.shared.release()
        throw error
    }
}

// Pins PricingEngine.shared to the repo-bundled table under the cross-suite
// gate — the engine otherwise prefers the machine's App Support override,
// making costUSD assertions host-dependent. Without the gate, parallel suites
// that reload the shared engine (PricingSyncerTests, PricingEngineTests)
// can swap the table mid-query and price models at 0.
func withBundledPricing<T>(_ body: () throws -> T) async rethrows -> T {
    try await withTestSerializer {
        let engine = PricingEngine.shared
        let original = engine.snapshot()
        defer { engine.reload(original) }
        engine.reload(PricingEngine.loadBundled())
        return try body()
    }
}
