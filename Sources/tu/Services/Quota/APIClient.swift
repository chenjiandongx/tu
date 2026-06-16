import Foundation

final class APIClient: Sendable {
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? APIClient.defaultSession()
    }

    func get(url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    // 60s URLSession.shared default is too long for a popover.
    static func defaultSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }
}

enum FetchError: Error, Equatable {
    case network
    case nonSuccess(Int)
}
