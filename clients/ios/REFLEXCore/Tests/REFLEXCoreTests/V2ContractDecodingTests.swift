import XCTest
@testable import REFLEXCore

/// Decode tests for the v2 contracts (docs/v2.md): the order timeline DTO,
/// the catalog product rating aggregates, and the v2.1 home fields
/// (campaign cover + event takeover).
final class V2ContractDecodingTests: XCTestCase {
    func testPickupTimelineLabelsPreserveOtherEventLabels() {
        for type in OrderTimelineStepType.allCases {
            XCTAssertEqual(type.displayName(isPickup: false), type.displayName)
            switch type {
            case .shipped:
                XCTAssertEqual(type.displayName(isPickup: true), "Авахад бэлэн")
            case .delivered:
                XCTAssertEqual(type.displayName(isPickup: true), "Авч дууссан")
            default:
                XCTAssertEqual(type.displayName(isPickup: true), type.displayName)
            }
        }
    }

    func testPickupFallbackStatusLabelsMatchTimeline() {
        for status in OrderStatus.allCases {
            XCTAssertEqual(status.displayName(isPickup: false), status.displayName)
            switch status {
            case .shipped:
                XCTAssertEqual(status.displayName(isPickup: true), "Авахад бэлэн")
            case .delivered:
                XCTAssertEqual(status.displayName(isPickup: true), "Авч дууссан")
            default:
                XCTAssertEqual(status.displayName(isPickup: true), status.displayName)
            }
        }
    }

    func testOrderTimelineDecodesStepsAndNullDates() async throws {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/orders/order-1/timeline", payload: [
            "orderId": "order-1",
            "status": "shipped",
            "steps": [
                ["type": "created", "at": "2026-09-01T00:00:00Z", "done": true],
                ["type": "paid", "at": "2026-09-01T01:00:00.500Z", "done": true],
                ["type": "confirmed", "at": "2026-09-01T02:00:00Z", "done": true],
                ["type": "shipped", "at": "2026-09-02T09:30:00Z", "done": true],
                ["type": "delivered", "at": NSNull(), "done": false],
            ],
        ])

        let timeline = try await OrderService(apiClient: apiClient).fetchOrderTimeline(orderId: "order-1")

        XCTAssertEqual(timeline.orderId, "order-1")
        XCTAssertEqual(timeline.status, "shipped")
        XCTAssertEqual(
            timeline.steps.map(\.type),
            [.created, .paid, .confirmed, .shipped, .delivered]
        )
        XCTAssertEqual(timeline.steps.filter(\.done).count, 4)
        XCTAssertEqual(timeline.steps[0].at, Date(timeIntervalSince1970: 1_788_220_800))
        XCTAssertNil(timeline.steps.last?.at)
    }

    func testOrderTimelineDecodesTerminalBranchTypes() async throws {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/orders/order-2/timeline", payload: [
            "orderId": "order-2",
            "status": "refunded",
            "steps": [
                ["type": "created", "at": "2026-09-01T00:00:00Z", "done": true],
                ["type": "refund_requested", "at": "2026-09-03T00:00:00Z", "done": true],
                ["type": "refunded", "at": "2026-09-04T00:00:00Z", "done": true],
            ],
        ])

        let timeline = try await OrderService(apiClient: apiClient).fetchOrderTimeline(orderId: "order-2")

        XCTAssertEqual(timeline.steps.map(\.type), [.created, .refundRequested, .refunded])
        XCTAssertTrue(timeline.steps[1].type.isTerminalBranch)
        XCTAssertEqual(timeline.steps[1].type.displayName, "Буцаалт хүссэн")
    }

    @MainActor
    func testCatalogProductDecodesRatingAggregates() async {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/products", payload: [
            catalogProduct(id: "rated", extra: ["ratingAvg": 4.6, "ratingCount": 12]),
            catalogProduct(id: "unrated", extra: [:]),
        ])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchProducts(force: true)

        let rated = service.products.first { $0.sourceId == "rated" }
        let unrated = service.products.first { $0.sourceId == "unrated" }
        XCTAssertEqual(rated?.ratingAvg, 4.6)
        XCTAssertEqual(rated?.ratingCount, 12)
        XCTAssertEqual(rated?.displayRating, "4.6")
        XCTAssertNil(unrated?.ratingAvg)
        XCTAssertEqual(unrated?.ratingCount, 0)
        XCTAssertNil(unrated?.displayRating)
    }

    @MainActor
    func testCatalogProductDecodesVideoUrlPresentAndAbsent() async {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/products", payload: [
            catalogProduct(id: "with-video", extra: ["videoUrl": "https://cdn.example.com/spin.mp4"]),
            catalogProduct(id: "without-video", extra: [:]),
            catalogProduct(id: "null-video", extra: ["videoUrl": NSNull()]),
        ])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchProducts(force: true)

        XCTAssertEqual(
            service.products.first { $0.sourceId == "with-video" }?.videoURL,
            "https://cdn.example.com/spin.mp4"
        )
        XCTAssertNil(service.products.first { $0.sourceId == "without-video" }?.videoURL)
        XCTAssertNil(service.products.first { $0.sourceId == "null-video" }?.videoURL)
    }

    @MainActor
    func testSimilarProductsUseCatalogDTOAndFailSoft() async {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/products/prod-1/similar", payload: [
            catalogProduct(id: "similar-1", extra: ["ratingAvg": 4.0, "ratingCount": 3]),
        ])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        let similar = await service.fetchSimilarProducts(productId: "prod-1")
        XCTAssertEqual(similar.map(\.sourceId), ["similar-1"])
        XCTAssertEqual(similar.first?.ratingCount, 3)

        let missing = await service.fetchSimilarProducts(productId: "prod-unknown")
        XCTAssertTrue(missing.isEmpty)
    }

    // MARK: - v2.1 home fields (campaign + takeover)

    @MainActor
    func testHomeDecodesCampaignAndTakeover() async {
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: homePayload(extra: [
            "campaign": [
                "title": "RETRO RUNNERS",
                "kicker": "Намар 2026",
                "imageUrl": "https://example.com/cover.jpg",
                "videoUrl": "https://example.com/cover.mp4",
                "deepLink": "reflex://category/shoes",
            ],
            "takeover": [
                "active": true,
                "title": "MIDNIGHT DROP",
                "subtitle": "Шинэ цуглуулга",
                "imageUrl": "https://example.com/event.jpg",
                "videoUrl": "https://example.com/event.mp4",
                "deepLink": "https://reflex.example/event",
                "endsAt": "2026-09-15T18:00:00Z",
            ],
        ]))
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()

        XCTAssertEqual(service.homeCampaign?.title, "RETRO RUNNERS")
        XCTAssertEqual(service.homeCampaign?.kicker, "Намар 2026")
        XCTAssertEqual(service.homeCampaign?.imageURL, "https://example.com/cover.jpg")
        XCTAssertEqual(service.homeCampaign?.videoURL, "https://example.com/cover.mp4")
        XCTAssertEqual(service.homeCampaign?.deepLink, "reflex://category/shoes")

        XCTAssertEqual(service.homeTakeover?.active, true)
        XCTAssertEqual(service.homeTakeover?.title, "MIDNIGHT DROP")
        XCTAssertEqual(service.homeTakeover?.subtitle, "Шинэ цуглуулга")
        XCTAssertEqual(service.homeTakeover?.videoURL, "https://example.com/event.mp4")
        XCTAssertEqual(service.homeTakeover?.deepLink, "https://reflex.example/event")
        // Expiry passes through exactly as sent (2026-09-15T18:00:00Z).
        XCTAssertEqual(service.homeTakeover?.endsAt, Date(timeIntervalSince1970: 1_789_495_200))
    }

    @MainActor
    func testHomeWithoutV21FieldsStillDecodes() async {
        // Old payloads / cached envelopes have no campaign or takeover keys;
        // decoding must succeed and the covers simply stay hidden.
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: homePayload())
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()

        XCTAssertEqual(service.featuredProducts.map(\.sourceId), ["feat-1"])
        XCTAssertNil(service.homeCampaign)
        XCTAssertNil(service.homeTakeover)
    }

    @MainActor
    func testHomeTakeoverDefaultsAndInvalidCampaignDropped() async {
        // Defensive decode: takeover without "active"/"endsAt" arms nothing,
        // and a campaign missing its image never reaches the UI.
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: homePayload(extra: [
            "campaign": ["title": "NO IMAGE"],
            "takeover": [
                "title": "SOFT DROP",
                "imageUrl": "https://example.com/soft.jpg",
            ],
        ]))
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()

        XCTAssertNil(service.homeCampaign)
        XCTAssertEqual(service.homeTakeover?.active, false)
        XCTAssertNil(service.homeTakeover?.endsAt)
        // Payloads without videoUrl (legacy) decode with nil video.
        XCTAssertNil(service.homeTakeover?.videoURL)
    }

    @MainActor
    func testHomeTakeoverEndsAtAcceptsOffsetAndFractionalDates() async {
        // Zod `datetime({ offset: true })` allows numeric offsets and
        // fractional seconds; both must parse instead of failing the payload.
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: homePayload(extra: [
            "takeover": [
                "active": true,
                "title": "OFFSET DROP",
                "imageUrl": "https://example.com/event.jpg",
                "endsAt": "2026-09-16T02:00:00.123+08:00",
            ],
        ]))
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()

        // 2026-09-16T02:00:00.123+08:00 == 2026-09-15T18:00:00.123Z
        XCTAssertEqual(
            service.homeTakeover?.endsAt?.timeIntervalSince1970 ?? 0,
            1_789_495_200.123,
            accuracy: 0.001
        )
    }

    @MainActor
    func testHomeTakeoverUnparseableEndsAtNeverFailsPayload() async {
        // A single bad date maps to nil; the rest of the home payload (rails,
        // takeover itself) must survive instead of bricking onto stale cache.
        let apiClient = V2ContractMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: homePayload(extra: [
            "takeover": [
                "active": true,
                "title": "WEIRD DATE",
                "imageUrl": "https://example.com/event.jpg",
                "endsAt": "not-a-date",
            ],
        ]))
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()

        XCTAssertEqual(service.featuredProducts.map(\.sourceId), ["feat-1"])
        XCTAssertEqual(service.homeTakeover?.title, "WEIRD DATE")
        XCTAssertNil(service.homeTakeover?.endsAt)
    }

    private func homePayload(extra: [String: Any] = [:]) -> [String: Any] {
        var payload: [String: Any] = [
            "campaigns": [],
            "featuredProducts": [catalogProduct(id: "feat-1", extra: [:])],
            "newArrivals": [],
            "categories": [],
            "homeSettings": [:],
        ]
        for (key, value) in extra {
            payload[key] = value
        }
        return payload
    }

    private func catalogProduct(id: String, extra: [String: Any]) -> [String: Any] {
        var product: [String: Any] = [
            "id": id, "name": "Product \(id)", "description": "Fixture",
            "price": 100_000, "sizes": ["M"], "stock": ["M": 1],
            "featured": false, "isNewArrival": false, "status": "active", "sortOrder": 0,
            "createdAt": "2026-09-01T00:00:00Z", "updatedAt": "2026-09-01T00:00:00Z",
            "images": [],
        ]
        for (key, value) in extra {
            product[key] = value
        }
        return product
    }
}

private final class V2ContractMockAPIClient: APIClientProtocol, @unchecked Sendable {
    private struct RouteKey: Hashable {
        let method: HTTPMethod
        let path: String
    }

    private var responses: [RouteKey: Any] = [:]

    func register(_ method: HTTPMethod, path: String, payload: Any) {
        responses[RouteKey(method: method, path: path)] = payload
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
        guard let payload = responses[RouteKey(method: method, path: path)] else {
            throw V2ContractTestError.missingResponse
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }
}

private enum V2ContractTestError: Error {
    case missingResponse
}
