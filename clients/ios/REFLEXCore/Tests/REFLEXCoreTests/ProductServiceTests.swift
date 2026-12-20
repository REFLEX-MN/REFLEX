import XCTest
import Observation
@testable import REFLEXCore

final class ProductServiceTests: XCTestCase {
    @MainActor
    func testCachedHomeIsPublishedBeforeFullCatalogRead() async throws {
        let homeData = try cachedHomeData()
        let productsData = try cachedProductsData(count: 1)
        let productsReadStarted = expectation(description: "Product cache read started")
        let releaseProductsRead = DispatchSemaphore(value: 0)
        defer { releaseProductsRead.signal() }
        let service = ProductService(
            apiClient: ProductServiceMockAPIClient(),
            cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            readCacheData: { url in
                if url.lastPathComponent.contains("home") { return homeData }
                productsReadStarted.fulfill()
                _ = releaseProductsRead.wait(timeout: .now() + 5)
                return productsData
            }
        )

        await fulfillment(of: [productsReadStarted], timeout: 3)
        XCTAssertTrue(service.hasHydratedHome)
        XCTAssertEqual(service.featuredProducts.first?.sourceId, "cached-0")
        XCTAssertFalse(service.hasHydratedProducts)

        releaseProductsRead.signal()
        await service.cacheHydrationTask?.value
        XCTAssertEqual(service.products.first?.sourceId, "cached-0")
    }

    @MainActor
    func testLateProductCacheCannotReplaceNetworkProducts() async throws {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/products", payload: [catalogProduct(id: "network")])
        let productsData = try cachedProductsData(count: 1)
        let productsReadStarted = expectation(description: "Product cache read started")
        let releaseProductsRead = DispatchSemaphore(value: 0)
        defer { releaseProductsRead.signal() }
        let cachedService = ProductService(
            apiClient: apiClient,
            cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            readCacheData: { url in
                if url.lastPathComponent.contains("home") { return nil }
                productsReadStarted.fulfill()
                _ = releaseProductsRead.wait(timeout: .now() + 5)
                return productsData
            }
        )

        await fulfillment(of: [productsReadStarted], timeout: 3)
        await cachedService.fetchProducts(force: true)
        releaseProductsRead.signal()
        await cachedService.cacheHydrationTask?.value
        XCTAssertEqual(cachedService.products.map(\.sourceId), ["network"])
        XCTAssertTrue(cachedService.hasHydratedProducts)
    }

    @MainActor
    func testOlderHomeCacheShowsProductsButNotTakeoverOrLive() async throws {
        let savedAt = Date().addingTimeInterval(-600)
        let homeData = try cachedHomeData(savedAt: savedAt, withTimeSensitiveItems: true)
        let productsData = try cachedProductsData(count: 1, savedAt: savedAt)
        let service = ProductService(
            apiClient: ProductServiceMockAPIClient(),
            cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            readCacheData: { url in url.lastPathComponent.contains("home") ? homeData : productsData }
        )

        await service.cacheHydrationTask?.value
        XCTAssertTrue(service.hasHydratedHome)
        XCTAssertEqual(service.featuredProducts.first?.sourceId, "cached-0")
        XCTAssertNil(service.homeTakeover)
        XCTAssertNil(service.homeLive)
        // The full product list keeps its short reuse window.
        XCTAssertFalse(service.hasHydratedProducts)
    }

    @MainActor
    func testRecentHomeCacheKeepsTakeoverAndLive() async throws {
        let homeData = try cachedHomeData(withTimeSensitiveItems: true)
        let service = ProductService(
            apiClient: ProductServiceMockAPIClient(),
            cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            readCacheData: { url in url.lastPathComponent.contains("home") ? homeData : nil }
        )

        await service.cacheHydrationTask?.value
        XCTAssertEqual(service.homeTakeover?.title, "MIDNIGHT DROP")
        XCTAssertEqual(service.homeLive?.url, "https://facebook.com/reflex/live")
    }

    @MainActor
    func testWeekOldHomeCacheStaysUnhydrated() async throws {
        let homeData = try cachedHomeData(savedAt: Date().addingTimeInterval(-8 * 24 * 60 * 60))
        let service = ProductService(
            apiClient: ProductServiceMockAPIClient(),
            cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            readCacheData: { url in url.lastPathComponent.contains("home") ? homeData : nil }
        )

        await service.cacheHydrationTask?.value
        XCTAssertFalse(service.hasHydratedHome)
        XCTAssertTrue(service.featuredProducts.isEmpty)
    }

    @MainActor
    func testCatalogCacheHydrationTimings() async throws {
        let homeData = try cachedHomeData()
        let productsData = try cachedProductsData(count: 500)
        var homeTimes: [Double] = []
        var totalTimes: [Double] = []

        for iteration in 0..<11 {
            let homePublished = expectation(description: "Home cache published")
            let startedAt = ContinuousClock.now
            let service = ProductService(
                apiClient: ProductServiceMockAPIClient(),
                cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                readCacheData: { url in url.lastPathComponent.contains("home") ? homeData : productsData }
            )
            withObservationTracking {
                _ = service.hasHydratedHome
            } onChange: {
                homePublished.fulfill()
            }

            await fulfillment(of: [homePublished], timeout: 5)
            let homeDuration = startedAt.duration(to: .now)
            await service.cacheHydrationTask?.value
            let totalDuration = startedAt.duration(to: .now)
            XCTAssertEqual(service.products.count, 500)
            if iteration > 0 {
                homeTimes.append(milliseconds(homeDuration))
                totalTimes.append(milliseconds(totalDuration))
            }
        }

        let sortedHomeTimes = homeTimes.sorted()
        let sortedTotalTimes = totalTimes.sorted()
        let homeMedian = (sortedHomeTimes[4] + sortedHomeTimes[5]) / 2
        let totalMedian = (sortedTotalTimes[4] + sortedTotalTimes[5]) / 2
        print("HOME_CACHE: homeBytes=\(homeData.count), productBytes=\(productsData.count), homeMedianMs=\(homeMedian), totalMedianMs=\(totalMedian)")
    }

    @MainActor
    func testShopReusesFreshHomeCategories() async {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/home", payload: [
            "campaigns": [],
            "featuredProducts": [],
            "newArrivals": [],
            "categories": [["id": "dresses", "name": "Dresses", "sortOrder": 1]],
            "homeSettings": [:],
        ])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchHome()
        await service.fetchCategories()

        XCTAssertEqual(service.categories.first?.id, "dresses")
        XCTAssertEqual(apiClient.requestedPaths, ["/v1/catalog/home"])
    }

    @MainActor
    func testEmptyCategoriesAreCachedAndCanBeForcedToRefresh() async {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/categories", payload: [])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchCategories(force: true)
        await service.fetchCategories()
        XCTAssertEqual(apiClient.requestedPaths.count, 1)

        await service.fetchCategories(force: true)
        XCTAssertEqual(apiClient.requestedPaths.count, 2)
    }

    @MainActor
    func testConcurrentCategoryRequestsShareOneFetch() async {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/categories", payload: [])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        async let first: Void = service.fetchCategories(force: true)
        async let second: Void = service.fetchCategories(force: true)
        _ = await (first, second)

        XCTAssertEqual(apiClient.requestedPaths, ["/v1/catalog/categories"])
    }

    @MainActor
    func testPublicProductListCachesEmptyResultsWithoutFirebaseSetup() async {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/products", payload: [])
        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)

        await service.fetchProducts(force: true)
        await service.fetchProducts()

        XCTAssertTrue(service.hasHydratedProducts)
        XCTAssertNil(service.productsError)
        XCTAssertEqual(apiClient.requestedPaths, ["/v1/catalog/products"])

        await service.fetchProducts(force: true)
        XCTAssertEqual(apiClient.requestedPaths.count, 2)
    }

    func testFetchCampaignsAcceptsBackendUrlLinkType() async {
        let apiClient = ProductServiceMockAPIClient()
        apiClient.register(.get, path: "/v1/catalog/campaigns", payload: [
            [
                "id": "campaign-1",
                "title": "External promo",
                "imageUrl": "https://example.com/campaign.jpg",
                "linkType": "url",
                "externalUrl": "https://example.com/promo",
                "isActive": true,
                "sortOrder": 0,
            ],
        ])

        let service = ProductService(apiClient: apiClient, cacheDirectory: nil)
        await service.fetchCampaigns()

        XCTAssertEqual(service.campaigns.first?.linkType, .external)
        XCTAssertEqual(service.campaigns.first?.externalURL, "https://example.com/promo")
    }

    private func catalogProduct(id: String) -> [String: Any] {
        [
            "id": id, "name": "Product \(id)", "description": String(repeating: "Local catalog fixture. ", count: 12),
            "price": 100_000, "sizes": ["M", "L"], "stock": ["M": 2, "L": 3],
            "featured": true, "isNewArrival": false, "status": "active", "sortOrder": 0,
            "createdAt": "2026-09-01T00:00:00Z", "updatedAt": "2026-09-01T12:00:00.123Z",
            "images": (0..<4).map { index in
                ["url": "https://example.invalid/\(id)-\(index).jpg", "isVideo": false, "sortOrder": index] as [String: Any]
            },
        ]
    }

    private func cachedHomeData(savedAt: Date = Date(), withTimeSensitiveItems: Bool = false) throws -> Data {
        let products = (0..<24).map { catalogProduct(id: "cached-\($0)") }
        var payload: [String: Any] = [
            "campaigns": [], "categories": [], "homeSettings": [:],
            "featuredProducts": Array(products.prefix(8)),
            "newArrivals": Array(products.dropFirst(8).prefix(8)),
            "saleProducts": Array(products.suffix(8)),
        ]
        if withTimeSensitiveItems {
            payload["takeover"] = [
                "active": true,
                "title": "MIDNIGHT DROP",
                "imageUrl": "https://example.com/event.jpg",
            ]
            payload["live"] = ["active": true, "url": "https://facebook.com/reflex/live"]
        }
        return try JSONSerialization.data(withJSONObject: [
            "savedAt": savedAt.ISO8601Format(),
            "payload": payload,
        ])
    }

    private func cachedProductsData(count: Int, savedAt: Date = Date()) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "savedAt": savedAt.ISO8601Format(),
            "payload": (0..<count).map { catalogProduct(id: "cached-\($0)") },
        ])
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }
}

private final class ProductServiceMockAPIClient: APIClientProtocol, @unchecked Sendable {
    private struct RouteKey: Hashable {
        let method: HTTPMethod
        let path: String
    }

    private var responses: [RouteKey: Any] = [:]
    private(set) var requestedPaths: [String] = []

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
        requestedPaths.append(path)
        guard let payload = responses[RouteKey(method: method, path: path)] else {
            throw ProductServiceTestError.missingResponse
        }

        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }
}

private enum ProductServiceTestError: Error {
    case missingResponse
}
