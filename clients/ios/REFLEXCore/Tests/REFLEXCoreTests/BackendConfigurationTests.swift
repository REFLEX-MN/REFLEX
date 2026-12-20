import XCTest
@testable import REFLEXCore

final class BackendConfigurationTests: XCTestCase {
    func testDebugEnvironmentRequiresExplicitBaseURL() {
        XCTAssertThrowsError(
            try BackendConfigurationService(infoDictionary: [
                "REFLEX_ENV_NAME": "debug",
                "REFLEX_APP_CHECK_DEBUG": "YES",
            ])
        ) { error in
            XCTAssertEqual(
                error as? BackendConfigurationError,
                .missingBaseURL(environment: .dev)
            )
        }
    }

    func testDebugEnvironmentUsesExplicitBaseURL() throws {
        let service = try BackendConfigurationService(infoDictionary: [
            "REFLEX_ENV_NAME": "debug",
            "REFLEX_BACKEND_BASE_URL": "https://staging.example.com/api",
            "REFLEX_APP_CHECK_DEBUG": "YES",
        ])

        XCTAssertEqual(service.configuration.environment, .dev)
        XCTAssertEqual(service.configuration.baseURL.absoluteString, "https://staging.example.com/api")
        XCTAssertTrue(service.configuration.appCheckDebugEnabled)
    }

    func testProductionFallsBackToDefaultURL() throws {
        let service = try BackendConfigurationService(infoDictionary: [
            "REFLEX_ENV_NAME": "prod",
            "REFLEX_APP_CHECK_DEBUG": "NO",
        ])

        XCTAssertEqual(service.configuration.environment, .prod)
        XCTAssertEqual(
            service.configuration.baseURL.absoluteString,
            "https://api.example.invalid/api"
        )
        XCTAssertFalse(service.configuration.appCheckDebugEnabled)
    }
}
