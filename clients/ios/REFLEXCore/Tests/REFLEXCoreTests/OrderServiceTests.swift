import XCTest
@testable import REFLEXCore

final class OrderServiceTests: XCTestCase {
    func testParseOrderDataMapsImageAndArchiveFields() {
        let service = OrderService(apiClient: OrderServiceMockAPIClient())
        let createdAt = Date(timeIntervalSince1970: 1_720_000_000)
        let archivedAt = Date(timeIntervalSince1970: 1_720_000_600)

        let order = service.parseOrderData(
            id: "order-1",
            data: [
                "phone": "+97699112233",
                "address": "UB, SBD, 1-r khoroo",
                "items": [
                    [
                        "productId": "product-1",
                        "productName": "Dress",
                        "productImageUrl": "https://cdn.example.invalid/dress.jpg",
                        "size": "M",
                        "color": "Black",
                        "unitPrice": 120000,
                        "quantity": 1,
                    ],
                ],
                "total": 120000,
                "status": "confirmed",
                "paymentStatus": "paid",
                "paymentMethod": "qpay",
                "createdAt": createdAt,
                "customerArchivedAt": archivedAt,
            ]
        )

        XCTAssertEqual(order?.items.first?.productImageURL, "https://cdn.example.invalid/dress.jpg")
        XCTAssertEqual(order?.items.first?.color, "Black")
        XCTAssertEqual(order?.customerArchivedAt, archivedAt)
        XCTAssertTrue(order?.isArchived == true)
    }

    func testOrderItemDecodesMissingOrNullColor() throws {
        let productId = UUID().uuidString
        for colorField in ["", ",\"color\":null", ",\"color\":\"Blue\""] {
            let json = """
            {"productId":"\(productId)","productName":"Dress","size":"M","quantity":1,"price":120000\(colorField)}
            """
            let item = try JSONDecoder().decode(OrderItem.self, from: Data(json.utf8))
            XCTAssertEqual(item.color, colorField.contains("Blue") ? "Blue" : nil)
        }
    }

    func testAdminOrderItemsKeepColorInIdentity() {
        let black = AdminOrderItem(data: ["productId": "dress", "size": "M", "color": "Black"])
        let blue = AdminOrderItem(data: ["productId": "dress", "size": "M", "color": "Blue"])
        XCTAssertEqual(black.color, "Black")
        XCTAssertNotEqual(black.id, blue.id)
        XCTAssertNil(AdminOrderItem(data: ["productId": "dress", "size": "M"]).color)
    }

    func testArchiveAndUnarchiveUpdateLocalOrders() async throws {
        let apiClient = OrderServiceMockAPIClient()
        apiClient.register(.post, path: "/v1/orders/order-1/archive", payload: ["ok": true])
        apiClient.register(.post, path: "/v1/orders/order-1/unarchive", payload: ["ok": true])

        let service = OrderService(apiClient: apiClient)
        service.orders = [
            Order(
                id: "order-1",
                phone: "99112233",
                address: "UB",
                items: [
                    OrderItem(
                        productId: UUID(),
                        productName: "Dress",
                        productImageURL: "https://cdn.example.invalid/dress.jpg",
                        size: "M",
                        quantity: 1,
                        price: 120000
                    ),
                ],
                total: 120000,
                status: .confirmed,
                paymentMethod: "qpay",
                paymentStatus: .paid
            ),
        ]

        try await service.archiveOrder(orderId: "order-1")
        XCTAssertTrue(service.orders.first?.isArchived == true)

        try await service.unarchiveOrder(orderId: "order-1")
        XCTAssertFalse(service.orders.first?.isArchived == true)
        XCTAssertEqual(apiClient.requests.map(\.path), [
            "/v1/orders/order-1/archive",
            "/v1/orders/order-1/unarchive",
        ])
    }
}

private final class OrderServiceMockAPIClient: APIClientProtocol, @unchecked Sendable {
    struct RequestRecord {
        let path: String
        let method: HTTPMethod
    }

    private struct ResponseKey: Hashable {
        let path: String
        let method: HTTPMethod
    }

    private var responses: [ResponseKey: Data] = [:]
    private(set) var requests: [RequestRecord] = []

    func register(_ method: HTTPMethod, path: String, payload: Any) {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        responses[ResponseKey(path: path, method: method)] = data
    }

    func request<Response>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String : String]?
    ) async throws -> Response where Response : Decodable, Response : Sendable {
        requests.append(RequestRecord(path: path, method: method))
        let key = ResponseKey(path: path, method: method)
        guard let data = responses[key] else {
            throw BackendAPIError.transport("Missing mock response")
        }
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }
}
