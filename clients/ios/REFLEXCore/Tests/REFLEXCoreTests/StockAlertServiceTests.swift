import XCTest
@testable import REFLEXCore

/// Contract tests for GET /v1/stock-alerts v2 fields: `status`
/// ("active"|"triggered", missing reads as "active") and `triggeredAt`
/// (ISO 8601 or null), which drive the home screen's armed chips and the
/// most-recent Ирлээ card.
final class StockAlertServiceTests: XCTestCase {
    @MainActor
    func testHydrateSplitsActiveAndTriggeredAlerts() async {
        let apiClient = StockAlertMockAPIClient(payload: [
            alert(productId: "p-armed", size: "M", status: "active", triggeredAt: nil),
            alert(productId: "p-old", size: "L", status: "triggered", triggeredAt: "2026-09-01T10:00:00Z"),
            alert(productId: "p-new", size: "S", status: "triggered", triggeredAt: "2026-09-08T10:00:00.250Z"),
        ])
        let service = StockAlertService(apiClient: apiClient)

        await service.hydrate()

        XCTAssertEqual(service.activeAlertKeys, ["p-armed|M"])
        XCTAssertEqual(service.triggeredAlerts.map(\.productId), ["p-new", "p-old"])
        XCTAssertTrue(service.hasAlert(productId: "p-armed", size: "M"))
        XCTAssertFalse(service.hasAlert(productId: "p-new", size: "S"))
        // Fractional-seconds triggeredAt parses instead of dropping to nil.
        XCTAssertNotNil(service.triggeredAlerts.first?.triggeredAt)
    }

    @MainActor
    func testHydrateTreatsMissingStatusAsActive() async {
        // Pre-contract backends send neither status nor triggeredAt.
        let apiClient = StockAlertMockAPIClient(payload: [
            ["productId": "p-legacy", "size": "M"],
        ])
        let service = StockAlertService(apiClient: apiClient)

        await service.hydrate()

        XCTAssertEqual(service.activeAlertKeys, ["p-legacy|M"])
        XCTAssertTrue(service.triggeredAlerts.isEmpty)
    }

    @MainActor
    func testHydrateKeepsTriggeredAlertWithUnparseableDate() async {
        // One weird date must not drop the alert or fail the list.
        let apiClient = StockAlertMockAPIClient(payload: [
            alert(productId: "p-odd", size: "M", status: "triggered", triggeredAt: "soon"),
        ])
        let service = StockAlertService(apiClient: apiClient)

        await service.hydrate()

        XCTAssertEqual(service.triggeredAlerts.map(\.productId), ["p-odd"])
        XCTAssertNil(service.triggeredAlerts.first?.triggeredAt)
    }

    @MainActor
    func testResubscribeClearsTriggeredEntry() async {
        let apiClient = StockAlertMockAPIClient(payload: [
            alert(productId: "p-1", size: "M", status: "triggered", triggeredAt: "2026-09-08T10:00:00Z"),
        ])
        let service = StockAlertService(apiClient: apiClient)
        await service.hydrate()

        try? await service.addAlert(productId: "p-1", size: "M")

        XCTAssertTrue(service.triggeredAlerts.isEmpty)
        XCTAssertTrue(service.hasAlert(productId: "p-1", size: "M"))
    }

    private func alert(productId: String, size: String, status: String, triggeredAt: String?) -> [String: Any] {
        [
            "id": "user_\(productId)_\(size)",
            "userId": "user",
            "productId": productId,
            "size": size,
            "status": status,
            "createdAt": "2026-08-01T00:00:00Z",
            "triggeredAt": triggeredAt as Any? ?? NSNull(),
        ]
    }
}

private final class StockAlertMockAPIClient: APIClientProtocol, @unchecked Sendable {
    private let payload: [[String: Any]]

    init(payload: [[String: Any]]) {
        self.payload = payload
    }

    func request<Response>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String: String]?
    ) async throws -> Response where Response: Decodable & Sendable {
        // GETs return the alert list; mutations return an empty body like the
        // real client tolerates.
        let object: Any = method == .get ? payload : [:]
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        if let empty = EmptyResponse() as? Response, Response.self == EmptyResponse.self {
            return empty
        }
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }
}
