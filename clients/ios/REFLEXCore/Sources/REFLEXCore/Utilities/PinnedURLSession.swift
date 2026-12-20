import Foundation

// MARK: - URLSession Factory

public extension URLSession {
    /// Creates a configured URLSession for API requests
    static func pinnedSession(for qpay: Bool = true) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration)
    }
}
