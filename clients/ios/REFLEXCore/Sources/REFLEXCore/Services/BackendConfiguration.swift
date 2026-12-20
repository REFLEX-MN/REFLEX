import Foundation

public enum BackendEnvironment: String, Sendable {
    case dev
    case staging
    case prod

    public static func current(bundle: Bundle = .main) -> BackendEnvironment {
        let rawValue = (bundle.object(forInfoDictionaryKey: "REFLEX_ENV_NAME") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch rawValue {
        case "dev", "debug":
            return .dev
        case "staging":
            return .staging
        case "prod", "release", nil, "":
            return .prod
        default:
            return .prod
        }
    }

    public var defaultBaseURLString: String? {
        switch self {
        case .prod:
            return "https://api.example.invalid/api"
        case .dev, .staging:
            return nil
        }
    }
}

public struct BackendConfiguration: Sendable {
    public let environment: BackendEnvironment
    public let baseURL: URL
    public let appCheckDebugEnabled: Bool

    public init(environment: BackendEnvironment, baseURL: URL, appCheckDebugEnabled: Bool) {
        self.environment = environment
        self.baseURL = baseURL
        self.appCheckDebugEnabled = appCheckDebugEnabled
    }
}

public protocol BackendConfigurationProviding: Sendable {
    var configuration: BackendConfiguration { get }
}

public enum BackendConfigurationError: LocalizedError, Equatable, Sendable {
    case missingBaseURL(environment: BackendEnvironment)
    case invalidBaseURL(String)

    public var errorDescription: String? {
        switch self {
        case .missingBaseURL(let environment):
            return "REFLEX_BACKEND_BASE_URL must be set for \(environment.rawValue) builds"
        case .invalidBaseURL(let value):
            return "REFLEX_BACKEND_BASE_URL is invalid: \(value)"
        }
    }
}

public final class BackendConfigurationService: BackendConfigurationProviding, @unchecked Sendable {
    public static let shared = BackendConfigurationService()

    public let configuration: BackendConfiguration

    public init(bundle: Bundle = .main) {
        if let override = QARuntime.backendOverride {
            configuration = override
            return
        }
        do {
            configuration = try Self.resolveConfiguration {
                bundle.object(forInfoDictionaryKey: $0)
            }
        } catch {
#if DEBUG
            preconditionFailure(error.localizedDescription)
#else
            configuration = Self.releaseFallbackConfiguration(bundle: bundle)
#endif
        }
    }

    public init(infoDictionary: [String: Any]) throws {
        configuration = try Self.resolveConfiguration {
            infoDictionary[$0]
        }
    }

    public static func resolveConfiguration(
        valueForKey: (String) -> Any?
    ) throws -> BackendConfiguration {
        let environment = Self.environment(valueForKey: valueForKey)
        let appCheckDebugEnabled = Self.parseBool(valueForKey("REFLEX_APP_CHECK_DEBUG"))
            ?? (environment != .prod)
        let configuredBaseURL = (valueForKey("REFLEX_BACKEND_BASE_URL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBaseURLString: String

        if let configuredBaseURL, !configuredBaseURL.isEmpty {
            resolvedBaseURLString = configuredBaseURL
        } else if let defaultBaseURLString = environment.defaultBaseURLString {
            resolvedBaseURLString = defaultBaseURLString
        } else {
            throw BackendConfigurationError.missingBaseURL(environment: environment)
        }

        guard let resolvedBaseURL = URL(string: resolvedBaseURLString) else {
            throw BackendConfigurationError.invalidBaseURL(resolvedBaseURLString)
        }

        return BackendConfiguration(
            environment: environment,
            baseURL: resolvedBaseURL,
            appCheckDebugEnabled: appCheckDebugEnabled
        )
    }

    private static func environment(valueForKey: (String) -> Any?) -> BackendEnvironment {
        let rawValue = (valueForKey("REFLEX_ENV_NAME") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch rawValue {
        case "dev", "debug":
            return .dev
        case "staging":
            return .staging
        case "prod", "release", nil, "":
            return .prod
        default:
            return .prod
        }
    }

    private static func releaseFallbackConfiguration(bundle: Bundle) -> BackendConfiguration {
        let environment = BackendEnvironment.current(bundle: bundle)
        let baseURL = URL(string: environment.defaultBaseURLString ?? BackendEnvironment.prod.defaultBaseURLString!)!
        let appCheckDebugEnabled = Self.parseBool(bundle.object(forInfoDictionaryKey: "REFLEX_APP_CHECK_DEBUG"))
            ?? (environment != .prod)
        return BackendConfiguration(
            environment: environment,
            baseURL: baseURL,
            appCheckDebugEnabled: appCheckDebugEnabled
        )
    }

    private static func parseBool(_ value: Any?) -> Bool? {
        switch value {
        case let bool as Bool:
            return bool
        case let string as String:
            switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes":
                return true
            case "0", "false", "no":
                return false
            default:
                return nil
            }
        default:
            return nil
        }
    }
}
