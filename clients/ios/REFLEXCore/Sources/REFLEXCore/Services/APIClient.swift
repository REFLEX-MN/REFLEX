import Foundation
import FirebaseAuth
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

public protocol AuthTokenProviding: Sendable {
    func currentIDToken(forceRefresh: Bool) async throws -> String?
}

public protocol AppCheckTokenProviding: Sendable {
    func currentAppCheckToken() async -> String?
}

public protocol APIClientProtocol: Sendable {
    func request<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String: String]?
    ) async throws -> Response
}

public extension APIClientProtocol {
    func request<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?
    ) async throws -> Response {
        try await request(
            path,
            method: method,
            body: body,
            requiresAuth: requiresAuth,
            requiresAppCheck: requiresAppCheck,
            idempotencyKey: idempotencyKey,
            queryItems: queryItems,
            headers: nil
        )
    }
}

public extension AuthTokenProviding {
    func currentIDToken() async throws -> String? {
        try await currentIDToken(forceRefresh: false)
    }
}

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

public struct EmptyResponse: Decodable, Sendable {
    public init() {}
}

public struct BackendErrorResponse: Decodable, Sendable {
    public let error: String
    public let code: String
    public let details: [String: String]?

    public init(error: String, code: String, details: [String: String]?) {
        self.error = error
        self.code = code
        self.details = details
    }
}

public enum BackendAPIError: LocalizedError, Sendable {
    case unauthenticated
    case invalidResponse
    case transport(String)
    case server(statusCode: Int, response: BackendErrorResponse)

    public var errorDescription: String? {
        switch self {
        case .unauthenticated:
            return "Нэвтрэлт шаардлагатай байна"
        case .invalidResponse:
            return "Серверийн хариу буруу байна"
        case .transport(let message):
            return message
        case .server(_, let response):
            return response.error
        }
    }
}

public final class FirebaseAuthTokenProvider: AuthTokenProviding, @unchecked Sendable {
    public static let shared = FirebaseAuthTokenProvider()

    public init() {}

    public func currentIDToken(forceRefresh: Bool) async throws -> String? {
        if QARuntime.isUnitTesting && !QARuntime.isEmulatorEnabled { return nil }
        // The auth accessor configures Firebase on first use, so an authed
        // request fired before launch setup finishes still gets its token.
        guard let user = FirebaseConfig.auth.currentUser else { return nil }
        let tokenResult = try await user.getIDTokenResult(forcingRefresh: forceRefresh)
        return tokenResult.token
    }
}

public final class FirebaseAppCheckTokenProvider: AppCheckTokenProviding, @unchecked Sendable {
    public static let shared = FirebaseAppCheckTokenProvider()

    public init() {}

    public func currentAppCheckToken() async -> String? {
        guard !QARuntime.suppressesExternalServices else { return nil }
#if canImport(FirebaseAppCheck)
        FirebaseConfig.configureIfNeeded()
        do {
            let token = try await AppCheck.appCheck().token(forcingRefresh: false)
            return token.token
        } catch {
            return nil
        }
#else
        return nil
#endif
    }
}

public final class APIClient: APIClientProtocol, @unchecked Sendable {
    public static let shared = APIClient()

    private let session: URLSession
    private let configurationProvider: BackendConfigurationProviding
    private let authTokenProvider: AuthTokenProviding
    private let appCheckTokenProvider: AppCheckTokenProviding

    public init(
        session: URLSession? = nil,
        configurationProvider: BackendConfigurationProviding = BackendConfigurationService.shared,
        authTokenProvider: AuthTokenProviding = FirebaseAuthTokenProvider.shared,
        appCheckTokenProvider: AppCheckTokenProviding = FirebaseAppCheckTokenProvider.shared
    ) {
        self.session = session ?? QARuntime.serviceSession
        self.configurationProvider = configurationProvider
        self.authTokenProvider = authTokenProvider
        self.appCheckTokenProvider = appCheckTokenProvider
    }

    public func request<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod = .get,
        body: (any Encodable & Sendable)? = nil,
        requiresAuth: Bool = false,
        requiresAppCheck: Bool = false,
        idempotencyKey: String? = nil,
        queryItems: [URLQueryItem]? = nil,
        headers: [String: String]? = nil
    ) async throws -> Response {
        try await performRequest(
            path,
            method: method,
            body: body,
            requiresAuth: requiresAuth,
            requiresAppCheck: requiresAppCheck,
            idempotencyKey: idempotencyKey,
            queryItems: queryItems,
            headers: headers,
            forceRefreshAuthToken: false,
            canRetryAuthFailure: true
        )
    }

    private func performRequest<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String: String]?,
        forceRefreshAuthToken: Bool,
        canRetryAuthFailure: Bool
    ) async throws -> Response {
        let url = try makeURL(path: path, queryItems: queryItems)
        try QARuntime.validateServiceURL(url)
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body {
            request.httpBody = try JSONEncoder.backendEncoder.encode(AnyEncodable(value: body))
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if let idempotencyKey, !idempotencyKey.isEmpty {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }

        if requiresAuth {
            guard let token = try await authTokenProvider.currentIDToken(forceRefresh: forceRefreshAuthToken), !token.isEmpty else {
                throw BackendAPIError.unauthenticated
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if requiresAppCheck, let token = await appCheckTokenProvider.currentAppCheckToken(), !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Firebase-AppCheck")
        }

        headers?.forEach { header, value in
            request.setValue(value, forHTTPHeaderField: header)
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw BackendAPIError.invalidResponse
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                let decoded = try? JSONDecoder.backendDecoder.decode(BackendErrorResponse.self, from: data)
                if canRetryAuthFailure && requiresAuth && [401, 403].contains(httpResponse.statusCode) {
                    return try await performRequest(
                        path,
                        method: method,
                        body: body,
                        requiresAuth: requiresAuth,
                        requiresAppCheck: requiresAppCheck,
                        idempotencyKey: idempotencyKey,
                        queryItems: queryItems,
                        headers: headers,
                        forceRefreshAuthToken: true,
                        canRetryAuthFailure: false
                    )
                }
                throw BackendAPIError.server(
                    statusCode: httpResponse.statusCode,
                    response: decoded ?? BackendErrorResponse(error: "Server error", code: "server_error", details: nil)
                )
            }

            if Response.self == EmptyResponse.self, data.isEmpty {
                return EmptyResponse() as! Response
            }

            do {
                return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
            } catch {
                if Response.self == EmptyResponse.self {
                    return EmptyResponse() as! Response
                }
                throw BackendAPIError.invalidResponse
            }
        } catch let error as BackendAPIError {
            throw error
        } catch {
            throw BackendAPIError.transport(error.localizedDescription)
        }
    }

    private func makeURL(path: String, queryItems: [URLQueryItem]?) throws -> URL {
        let baseURL = configurationProvider.configuration.baseURL
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw BackendAPIError.invalidResponse
        }

        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let suffixPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + [basePath, suffixPath].filter { !$0.isEmpty }.joined(separator: "/")
        if let queryItems, !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw BackendAPIError.invalidResponse
        }
        return url
    }
}

private struct AnyEncodable: Encodable {
    let value: any Encodable

    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

public extension JSONDecoder {
    // Shared instance: decode-only use is safe across threads, and nothing
    // mutates the configuration after creation.
    static let backendDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = BackendDateParser.fractionalSecondsDate(from: value) {
                return date
            }
            if let date = BackendDateParser.internetDate(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(value)")
        }
        return decoder
    }()
}

public extension JSONEncoder {
    static let backendEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

public enum BackendDateParser {
    private static let fractionalSecondsStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let internetDateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
    // ISO8601DateFormatter accepts numeric UTC offsets ("+08:00") that the
    // format styles above reject; both are legal per the backend's Zod
    // `z.string().datetime({ offset: true })` fields. Thread-safe since iOS 10.
    private static let fractionalSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let internetDateFormatter = ISO8601DateFormatter()

    static func fractionalSecondsDate(from value: String) -> Date? {
        try? fractionalSecondsStyle.parse(value)
    }

    static func internetDate(from value: String) -> Date? {
        try? internetDateStyle.parse(value)
    }

    /// Fractional-seconds-then-plain ISO 8601 parse (offsets allowed), nil on
    /// failure. Use wherever one unparseable date must not fail a whole payload.
    public static func lenientDate(from value: String) -> Date? {
        fractionalSecondsDate(from: value)
            ?? internetDate(from: value)
            ?? fractionalSecondsFormatter.date(from: value)
            ?? internetDateFormatter.date(from: value)
    }
}
