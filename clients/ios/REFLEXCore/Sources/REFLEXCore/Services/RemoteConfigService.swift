import Foundation
import FirebaseRemoteConfig

/// Firebase Remote Config service for dynamic configuration
@Observable
public final class RemoteConfigService {
    public static let shared = RemoteConfigService()

    private let remoteConfig: RemoteConfig?
    private(set) var isConfigured = false
    public private(set) var isAppVersionSupported = true

    /// True when this build is below `minimumAppVersion` and `forceUpdate` is on.
    /// The customer app blocks usage behind an update screen while this is true.
    public private(set) var updateRequired = false

    /// Admin-app counterpart of `updateRequired`, driven by the
    /// `adminMinimumAppVersion` / `adminForceUpdate` keys.
    public private(set) var adminUpdateRequired = false

    // MARK: - Algolia

    public var algoliaAppId: String {
        remoteConfig?["algoliaAppId"].stringValue ?? ""
    }

    public var algoliaSearchApiKey: String {
        remoteConfig?["algoliaSearchApiKey"].stringValue ?? ""
    }

    // MARK: - App Version

    public var minimumAppVersion: String {
        remoteConfig?["minimumAppVersion"].stringValue ?? ""
    }

    public var latestAppVersion: String {
        remoteConfig?["latestAppVersion"].stringValue ?? ""
    }

    public var forceUpdate: Bool {
        remoteConfig?["forceUpdate"].boolValue ?? false
    }

    /// App Store listing URL used by the forced-update screen.
    public var appStoreUrl: String {
        remoteConfig?["appStoreUrl"].stringValue ?? ""
    }

    // MARK: - Admin App Version

    public var adminMinimumAppVersion: String {
        remoteConfig?["adminMinimumAppVersion"].stringValue ?? ""
    }

    public var adminForceUpdate: Bool {
        remoteConfig?["adminForceUpdate"].boolValue ?? false
    }

    /// Where staff get the new admin build (TestFlight link). Empty means the
    /// update screen shows contact-the-developer instructions instead.
    public var adminUpdateUrl: String {
        remoteConfig?["adminUpdateUrl"].stringValue ?? ""
    }

    // MARK: - Initialization

    private init() {
        guard !QARuntime.suppressesExternalServices else {
            remoteConfig = nil
            return
        }
        FirebaseConfig.configureIfNeeded()
        let remoteConfig = RemoteConfig.remoteConfig()
        self.remoteConfig = remoteConfig

        // Configure settings
        let settings = RemoteConfigSettings()
        #if DEBUG
        // Fetch more frequently in debug mode
        settings.minimumFetchInterval = 0
        #else
        // Cache for 1 hour in production
        settings.minimumFetchInterval = 3600
        #endif
        remoteConfig.configSettings = settings

        // Set default values (obfuscated fallbacks)
        remoteConfig.setDefaults([
            "algoliaAppId": ObfuscatedStrings.algoliaAppId as NSObject,
            "algoliaSearchApiKey": ObfuscatedStrings.algoliaSearchApiKey as NSObject,
            "minimumAppVersion": "1.0.0" as NSObject,
            "latestAppVersion": "1.0.0" as NSObject,
            "forceUpdate": false as NSObject,
            "appStoreUrl": "" as NSObject,
            // Fail closed: these mirror the published remoteconfig.json values
            // so an offline/pre-fetch launch still gates outdated admin builds
            // instead of silently disabling the gate.
            "adminMinimumAppVersion": "1.1" as NSObject,
            "adminForceUpdate": true as NSObject,
            "adminUpdateUrl": "" as NSObject
        ])
    }

    // MARK: - Fetch Configuration

    /// Fetches and activates remote configuration
    /// Call this early in app lifecycle (e.g., AppDelegate or App init)
    @discardableResult
    public func fetchAndActivate() async -> Bool {
        guard let remoteConfig else { return false }
        do {
            let status = try await remoteConfig.fetchAndActivate()

            switch status {
            case .successFetchedFromRemote, .successUsingPreFetchedData:
                isConfigured = true
                return true
            case .error:
                return false
            @unknown default:
                return false
            }
        } catch {
            return false
        }
    }

    /// Forces a fresh fetch (ignoring cache)
    public func forceFetch() async -> Bool {
        guard let remoteConfig else { return false }
        do {
            _ = try await remoteConfig.fetch(withExpirationDuration: 0)
            try await remoteConfig.activate()
            isConfigured = true
            return true
        } catch {
            return false
        }
    }

    // MARK: - Version Checking

    /// Check if current app version is supported
    /// Call this after fetchAndActivate
    public func checkAppVersion() {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let minimum = minimumAppVersion

        guard !minimum.isEmpty else {
            isAppVersionSupported = true
            updateRequired = false
            return
        }

        let isSupported = compareVersions(currentVersion, minimum) >= 0
        isAppVersionSupported = isSupported
        updateRequired = !isSupported && forceUpdate

        if !isSupported {
            // Send alert about outdated version
            AlertService.shared.sendVersionAlert(
                currentVersion: currentVersion,
                minimumVersion: minimum
            )
        }
    }

    /// Admin-app version gate. Call after fetchAndActivate from the admin app.
    /// No outdated-version alert here — the admin sets this policy themselves.
    public func checkAdminAppVersion() {
        adminUpdateRequired = versionGateTriggered(
            minimum: adminMinimumAppVersion,
            force: adminForceUpdate
        )
    }

    /// One-call admin gate refresh: fetch config, then re-evaluate. Launch
    /// and foreground both go through here so the two paths cannot drift.
    public func refreshAdminVersionGate() async {
        await fetchAndActivate()
        checkAdminAppVersion()
    }

    private var currentBundleVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private func versionGateTriggered(minimum: String, force: Bool) -> Bool {
        guard !minimum.isEmpty, force else { return false }
        return compareVersions(currentBundleVersion, minimum) < 0
    }

    /// Compare semantic versions (returns -1, 0, or 1).
    /// Suffix-tolerant: only each component's leading digits count and a
    /// digitless component is 0 — "1.2-beta" parses as [1, 2], never as a
    /// shorter (and therefore lower) version that would lock the build out.
    private func compareVersions(_ v1: String, _ v2: String) -> Int {
        func numericParts(_ version: String) -> [Int] {
            version.split(separator: ".").map { component in
                Int(component.prefix(while: { $0.isNumber })) ?? 0
            }
        }
        let parts1 = numericParts(v1)
        let parts2 = numericParts(v2)

        let maxLength = max(parts1.count, parts2.count)

        for i in 0..<maxLength {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0

            if p1 < p2 { return -1 }
            if p1 > p2 { return 1 }
        }

        return 0
    }
}
