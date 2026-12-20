import XCTest
import FirebaseCore
import FirebaseFirestore
@testable import REFLEXCore

final class QARuntimeTests: XCTestCase {
    #if DEBUG
    func testEmulatorSDKBootstrapUsesOnlyNamedDemoApp() throws {
        guard let configuration = QARuntime.configuration else {
            throw XCTSkip("Run separately with REFLEX_QA_EMULATORS=1")
        }
        FirebaseConfig.configureIfNeeded()
        let app = try XCTUnwrap(FirebaseApp.app(name: "reflex-qa"))
        XCTAssertNil(FirebaseApp.app())
        XCTAssertEqual(app.options.projectID, configuration.projectId)
        XCTAssertFalse(app.isDataCollectionDefaultEnabled)
        XCTAssertEqual(FirebaseConfig.auth.app?.name, "reflex-qa")
        XCTAssertEqual(FirebaseConfig.db.settings.host, "\(configuration.host):\(configuration.firestorePort)")
        XCTAssertFalse(FirebaseConfig.db.settings.isSSLEnabled)
        XCTAssertTrue(FirebaseConfig.db.settings.cacheSettings is MemoryCacheSettings)
        XCTAssertEqual(QARuntime.backendOverride?.baseURL, configuration.backendURL)
    }

    func testQARequiresExplicitOptInAndDefaultsToReleaseQARunner() throws {
        XCTAssertNil(try EmulatorConfiguration.resolve(environment: [:]))
        let configuration = try XCTUnwrap(EmulatorConfiguration.resolve(environment: ["REFLEX_QA_EMULATORS": "1"]))
        XCTAssertEqual(configuration.projectId, "demo-reflex-release-qa")
        XCTAssertEqual(configuration.authPort, 19099)
        XCTAssertEqual(configuration.firestorePort, 18380)
        XCTAssertEqual(configuration.backendURL.absoluteString, "http://127.0.0.1:18787")
    }

    func testUnsafeQAConfigurationIsRejectedRatherThanFallingBack() {
        for override in [
            ["REFLEX_QA_EMULATORS": "0"],
            ["REFLEX_QA_PROJECT_ID": "real-production"],
            ["REFLEX_QA_PROJECT_ID": "demo-"],
            ["REFLEX_QA_HOST": "10.0.0.1"],
            ["REFLEX_QA_HOST": "localhost.example.com"],
            ["REFLEX_QA_AUTH_PORT": "0"],
            ["REFLEX_QA_FIRESTORE_PORT": "65536"],
            ["REFLEX_QA_BACKEND_URL": "https://api.example.com"],
            ["REFLEX_QA_BACKEND_URL": "http://127.0.0.1@evil.example.com"],
            ["REFLEX_QA_BACKEND_URL": "http://127.0.0.1:18787?redirect=https://example.com"],
        ] {
            let environment = ["REFLEX_QA_EMULATORS": "1"].merging(override) { _, replacement in replacement }
            XCTAssertThrowsError(try EmulatorConfiguration.resolve(environment: environment))
        }
        XCTAssertThrowsError(try EmulatorConfiguration.resolve(environment: ["REFLEX_QA_AUTH_PORT": "19099"]))
    }

    func testLocalPortsAreExplicitlyOverridableAndServiceQueriesAreAllowed() throws {
        let configuration = try XCTUnwrap(EmulatorConfiguration.resolve(environment: [
            "REFLEX_QA_EMULATORS": "1", "REFLEX_QA_AUTH_PORT": "19100",
            "REFLEX_QA_FIRESTORE_PORT": "18381", "REFLEX_QA_BACKEND_URL": "http://127.0.0.1:18788/api",
        ]))
        XCTAssertEqual(configuration.authPort, 19100)
        XCTAssertEqual(configuration.firestorePort, 18381)
        XCTAssertTrue(EmulatorConfiguration.isLoopbackURL(try XCTUnwrap(URL(string: "http://127.0.0.1:18788/api/products?limit=10"))))
        XCTAssertFalse(EmulatorConfiguration.isLoopbackURL(try XCTUnwrap(URL(string: "https://storage.googleapis.com/bucket/file"))))
    }

    @MainActor
    func testUnitHostStartupServicesDoNotConfigureFirebase() async {
        XCTAssertTrue(QARuntime.isUnitTesting)
        XCTAssertTrue(QARuntime.suppressesExternalServices)
        FirebaseConfig.configureIfNeeded()
        XCTAssertFalse(FirebaseConfig.isConfigured)
        XCTAssertNil(FirebaseApp.app())
        let fetched = await RemoteConfigService.shared.fetchAndActivate()
        XCTAssertFalse(fetched)
        XCTAssertFalse(RemoteConfigService.shared.adminForceUpdate)
        XCTAssertEqual(AlgoliaConfig.appId, "")
        AnalyticsService.trackAppOpen()
        AnalyticsService.setUserProperties(userId: "qa-only")
        let appCheckToken = await FirebaseAppCheckTokenProvider.shared.currentAppCheckToken()
        XCTAssertNil(appCheckToken)
        XCTAssertNil(FirebaseApp.app())
    }
    #endif
}
