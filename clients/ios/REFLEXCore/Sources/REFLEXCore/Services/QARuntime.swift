import Foundation

public enum QARuntime {
    public static var isUnitTesting: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            NSClassFromString("XCTestCase") != nil
        #else
        false
        #endif
    }

    public static var isEmulatorEnabled: Bool {
        #if DEBUG
        configuration != nil
        #else
        false
        #endif
    }

    public static var suppressesExternalServices: Bool {
        isUnitTesting || isEmulatorEnabled
    }

    static var backendOverride: BackendConfiguration? {
        #if DEBUG
        if let configuration {
            return BackendConfiguration(environment: .dev, baseURL: configuration.backendURL, appCheckDebugEnabled: false)
        }
        if isUnitTesting {
            return BackendConfiguration(environment: .dev, baseURL: URL(string: "http://127.0.0.1:1")!, appCheckDebugEnabled: false)
        }
        #endif
        return nil
    }

    static func validateServiceURL(_ url: URL) throws {
        #if DEBUG
        if isEmulatorEnabled, !EmulatorConfiguration.isLoopbackURL(url) {
            throw URLError(.unsupportedURL)
        }
        #endif
    }

    static var serviceSession: URLSession {
        #if DEBUG
        if isEmulatorEnabled { return emulatorSession }
        #endif
        return .shared
    }

    #if DEBUG
    static let configuration: EmulatorConfiguration? = {
        do {
            return try EmulatorConfiguration.resolve(environment: ProcessInfo.processInfo.environment)
        } catch {
            preconditionFailure("Unsafe REFLEX QA configuration: \(error)")
        }
    }()

    private static let emulatorSession = URLSession(
        configuration: .ephemeral,
        delegate: EmulatorRedirectDelegate(),
        delegateQueue: nil
    )
    #endif
}

#if DEBUG
struct EmulatorConfiguration: Equatable, Sendable {
    let projectId: String
    let host: String
    let authPort: Int
    let firestorePort: Int
    let backendURL: URL

    enum ConfigurationError: Error, Equatable {
        case invalid(String)
    }

    static func resolve(environment: [String: String]) throws -> EmulatorConfiguration? {
        let keys = environment.keys.filter { $0.hasPrefix("REFLEX_QA_") }
        guard !keys.isEmpty else { return nil }
        guard environment["REFLEX_QA_EMULATORS"] == "1" else {
            throw ConfigurationError.invalid("REFLEX_QA_EMULATORS must be 1")
        }
        let projectId = environment["REFLEX_QA_PROJECT_ID"] ?? "demo-reflex-release-qa"
        guard projectId.hasPrefix("demo-"), projectId.count > 5,
              projectId.count <= 30,
              projectId.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }) else {
            throw ConfigurationError.invalid("REFLEX_QA_PROJECT_ID must be a demo project")
        }
        let host = environment["REFLEX_QA_HOST"] ?? "127.0.0.1"
        guard isLoopbackHost(host) else { throw ConfigurationError.invalid("REFLEX_QA_HOST must be loopback") }
        let authPort = try port(environment["REFLEX_QA_AUTH_PORT"] ?? "19099")
        let firestorePort = try port(environment["REFLEX_QA_FIRESTORE_PORT"] ?? "18380")
        guard let backendURL = URL(string: environment["REFLEX_QA_BACKEND_URL"] ?? "http://127.0.0.1:18787"),
              isLoopbackURL(backendURL), backendURL.query == nil else {
            throw ConfigurationError.invalid("REFLEX_QA_BACKEND_URL must be loopback HTTP")
        }
        return EmulatorConfiguration(projectId: projectId, host: host, authPort: authPort, firestorePort: firestorePort, backendURL: backendURL)
    }

    static func isLoopbackURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "http", let host = components.host,
              isLoopbackHost(host), components.user == nil, components.password == nil,
              components.fragment == nil else { return false }
        return components.port.map { (1...65535).contains($0) } ?? true
    }

    private static func isLoopbackHost(_ host: String) -> Bool {
        ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
    }

    private static func port(_ value: String) throws -> Int {
        guard let port = Int(value), (1...65535).contains(port) else {
            throw ConfigurationError.invalid("Invalid emulator port")
        }
        return port
    }
}

private final class EmulatorRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let allowed = request.url.map(EmulatorConfiguration.isLoopbackURL) ?? false
        completionHandler(allowed ? request : nil)
    }
}
#endif
