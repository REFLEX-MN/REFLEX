import Foundation
import FirebaseCore
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

public enum AppCheckBootstrap {
    public static func configure(bundle: Bundle = .main) {
#if canImport(FirebaseAppCheck)
        #if DEBUG
        if QARuntime.suppressesExternalServices {
            AppCheck.setAppCheckProviderFactory(nil)
            return
        }
        #endif
        AppCheck.setAppCheckProviderFactory(ReflexAppCheckProviderFactory(bundle: bundle))
#endif
    }
}

#if canImport(FirebaseAppCheck)
private final class ReflexAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    private let environment: BackendEnvironment
    private let debugEnabled: Bool

    init(bundle: Bundle) {
        let configuration = BackendConfigurationService(bundle: bundle).configuration
        self.environment = configuration.environment
        self.debugEnabled = configuration.appCheckDebugEnabled
    }

    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
#if targetEnvironment(simulator)
        return AppCheckDebugProvider(app: app)
#else
        if debugEnabled || environment == .dev {
            return AppCheckDebugProvider(app: app)
        }

        if #available(iOS 14.0, *), let provider = AppAttestProvider(app: app) {
            return provider
        }

        return DeviceCheckProvider(app: app)
#endif
    }
}
#endif
