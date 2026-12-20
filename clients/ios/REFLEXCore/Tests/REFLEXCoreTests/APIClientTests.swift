import XCTest
@testable import REFLEXCore

final class APIClientTests: XCTestCase {
    override func setUp() async throws {
        try await MockURLProtocol.setHandler(nil)
    }

    func testAuthenticatedRequestRetriesOnceAfter401WithFreshToken() async throws {
        let client = makeClient(initialToken: "stale-token", refreshedToken: "fresh-token")

        let requestCounter = RequestCounter()
        try await MockURLProtocol.setHandler { request in
            let requestCount = await requestCounter.increment()
            if requestCount == 1 {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer stale-token")
                let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil))
                return (response, #"{"error":"Unauthorized","code":"unauthorized"}"#.data(using: .utf8)!)
            }

            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fresh-token")
            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, #"{"value":"ok"}"#.data(using: .utf8)!)
        }

        let response: EchoResponse = try await client.apiClient.request(
            "/v1/admin/products",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil,
            headers: nil
        )

        XCTAssertEqual(response.value, "ok")
        let requestCount = await requestCounter.value()
        let forceRefreshValues = await client.tokenProvider.recordedForceRefreshValues()
        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(forceRefreshValues, [false, true])
    }

    func testAuthenticatedRequestRetriesOnceAfter403WithFreshToken() async throws {
        let client = makeClient(initialToken: "stale-token", refreshedToken: "fresh-token")

        let requestCounter = RequestCounter()
        try await MockURLProtocol.setHandler { request in
            let requestCount = await requestCounter.increment()
            let statusCode = requestCount == 1 ? 403 : 200
            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil))
            let body = requestCount == 1
                ? #"{"error":"Forbidden","code":"forbidden"}"#
                : #"{"value":"ok"}"#
            return (response, body.data(using: .utf8)!)
        }

        let response: EchoResponse = try await client.apiClient.request(
            "/v1/admin/dashboard",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil,
            headers: nil
        )

        XCTAssertEqual(response.value, "ok")
        let requestCount = await requestCounter.value()
        let forceRefreshValues = await client.tokenProvider.recordedForceRefreshValues()
        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(forceRefreshValues, [false, true])
    }

    func testAuthenticatedRequestDoesNotRetryMoreThanOnce() async throws {
        let client = makeClient(initialToken: "stale-token", refreshedToken: "fresh-token")

        let requestCounter = RequestCounter()
        try await MockURLProtocol.setHandler { request in
            _ = await requestCounter.increment()
            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil))
            return (response, #"{"error":"Unauthorized","code":"unauthorized"}"#.data(using: .utf8)!)
        }

        do {
            let _: EchoResponse = try await client.apiClient.request(
                "/v1/admin/users",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil,
                headers: nil
            )
            XCTFail("Expected the retried request to fail")
        } catch let error as BackendAPIError {
            guard case let .server(statusCode, response) = error else {
                return XCTFail("Expected server error, got \(error)")
            }
            XCTAssertEqual(statusCode, 401)
            XCTAssertEqual(response.code, "unauthorized")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let requestCount = await requestCounter.value()
        let forceRefreshValues = await client.tokenProvider.recordedForceRefreshValues()
        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(forceRefreshValues, [false, true])
    }

    func testAuthenticatedRequestSurfacesRefreshFailure() async throws {
        let client = makeClient(
            initialToken: "stale-token",
            refreshedToken: nil,
            refreshError: MockTokenError(message: "Token refresh failed")
        )

        let requestCounter = RequestCounter()
        try await MockURLProtocol.setHandler { request in
            _ = await requestCounter.increment()
            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil))
            return (response, #"{"error":"Unauthorized","code":"unauthorized"}"#.data(using: .utf8)!)
        }

        do {
            let _: EchoResponse = try await client.apiClient.request(
                "/v1/admin/session",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil,
                headers: nil
            )
            XCTFail("Expected token refresh failure to surface")
        } catch let error as BackendAPIError {
            guard case let .transport(message) = error else {
                return XCTFail("Expected transport error, got \(error)")
            }
            XCTAssertEqual(message, "Token refresh failed")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let requestCount = await requestCounter.value()
        let forceRefreshValues = await client.tokenProvider.recordedForceRefreshValues()
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(forceRefreshValues, [false, true])
    }

    func testPostRequestWithJsonBodySetsJsonContentType() async throws {
        let client = makeClient(initialToken: nil, refreshedToken: nil)

        try await MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.httpMethod, HTTPMethod.post.rawValue)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")

            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, #"{"value":"ok"}"#.data(using: .utf8)!)
        }

        let response: EchoResponse = try await client.apiClient.request(
            "/v1/admin/bootstrap-allowlisted",
            method: .post,
            body: ["bootstrap": true],
            requiresAuth: false,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil,
            headers: nil
        )

        XCTAssertEqual(response.value, "ok")
    }

    private func makeClient(
        initialToken: String?,
        refreshedToken: String?,
        refreshError: (any Error & Sendable)? = nil
    ) -> (apiClient: APIClient, tokenProvider: MockAuthTokenProvider) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let tokenProvider = MockAuthTokenProvider(
            initialToken: initialToken,
            refreshedToken: refreshedToken,
            refreshError: refreshError
        )
        let apiClient = APIClient(
            session: session,
            configurationProvider: MockBackendConfigurationProvider(),
            authTokenProvider: tokenProvider,
            appCheckTokenProvider: MockAppCheckTokenProvider()
        )
        return (apiClient, tokenProvider)
    }
}

private struct EchoResponse: Decodable, Sendable {
    let value: String
}

private struct MockBackendConfigurationProvider: BackendConfigurationProviding {
    let configuration = BackendConfiguration(
        environment: .dev,
        baseURL: URL(string: "https://example.com")!,
        appCheckDebugEnabled: false
    )
}

private struct MockAppCheckTokenProvider: AppCheckTokenProviding {
    func currentAppCheckToken() async -> String? {
        nil
    }
}

private struct MockTokenError: LocalizedError, Sendable {
    let message: String

    var errorDescription: String? {
        message
    }
}

private actor RequestCounter {
    private var count = 0

    func increment() -> Int {
        count += 1
        return count
    }

    func value() -> Int {
        count
    }
}

private actor MockAuthTokenProvider: AuthTokenProviding {
    private let initialToken: String?
    private let refreshedToken: String?
    private let refreshError: (any Error & Sendable)?
    private var forceRefreshValues: [Bool] = []

    init(
        initialToken: String?,
        refreshedToken: String?,
        refreshError: (any Error & Sendable)? = nil
    ) {
        self.initialToken = initialToken
        self.refreshedToken = refreshedToken
        self.refreshError = refreshError
    }

    func currentIDToken(forceRefresh: Bool) async throws -> String? {
        forceRefreshValues.append(forceRefresh)
        if forceRefresh, let refreshError {
            throw refreshError
        }
        return forceRefresh ? refreshedToken : initialToken
    }

    func recordedForceRefreshValues() -> [Bool] {
        forceRefreshValues
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handlerStore = URLProtocolHandler()

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Task {
            do {
                guard let handler = await Self.handlerStore.handler() else {
                    throw MockTokenError(message: "Missing URL protocol handler")
                }
                let (response, data) = try await handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}

    static func setHandler(_ handler: (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))?) async throws {
        await handlerStore.setHandler(handler)
    }
}

private actor URLProtocolHandler {
    private var currentHandler: (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))?

    func setHandler(_ handler: (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))?) {
        currentHandler = handler
    }

    func handler() -> (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))? {
        currentHandler
    }
}
