import XCTest
import REFLEXCore
@testable import REFLEXAdmin

final class AdminStoreTests: XCTestCase {
    func testReviewModerationReappliesPendingFilter() async throws {
        let apiClient = StoreTestAPIClient()
        apiClient.register(.get, path: "/v1/admin/reviews", payload: [reviewPayload(id: "review-1", status: "pending")])
        apiClient.register(.patch, path: "/v1/admin/reviews/review-1", payload: reviewPayload(id: "review-1", status: "approved"))

        let feedbackService = LiveAdminFeedbackService(service: AdminService(apiClient: apiClient))
        let store = await MainActor.run { ReviewListStore(feedbackService: feedbackService) }

        await store.reload()
        let review = await MainActor.run { store.reviews[0] }
        let success = await store.updateReviewStatus(review: review, to: "approved")

        XCTAssertTrue(success)
        await MainActor.run {
            XCTAssertEqual(store.selectedFilter, .pending)
            XCTAssertTrue(store.reviews.isEmpty)
        }
    }

    func testPaidPreorderOrderWaitsForGoodsBeforeShipping() {
        let preorder = makeOrder(status: .confirmed, preorder: true)
        XCTAssertTrue(preorder.hasPreorderItems)
        let preorderStep = AdminOrderFlow.nextStep(for: preorder.status, hasPreorderItems: preorder.hasPreorderItems)
        XCTAssertEqual(preorderStep?.status, .processing)
        XCTAssertEqual(preorderStep?.title, "БАРАА ИРСЭН")
        // Goods arrived: processing ships like any other order.
        XCTAssertEqual(AdminOrderFlow.nextStep(for: .processing, hasPreorderItems: true)?.status, .shipped)

        let normal = makeOrder(status: .confirmed)
        XCTAssertFalse(normal.hasPreorderItems)
        XCTAssertEqual(AdminOrderFlow.nextStep(for: normal.status, hasPreorderItems: normal.hasPreorderItems)?.status, .shipped)
    }

    func testDuplicateReportLoadSelectsNothing() async {
        let apiClient = StoreTestAPIClient()
        apiClient.register(.post, path: "/v1/admin/maintenance/find-duplicate-products", payload: [
            "totalProducts": 2,
            "duplicateGroups": [
                [
                    "key": "coat",
                    "products": [
                        ["id": "product-1", "name": "Coat", "createdAt": "2025-01-01T00:00:00.000Z"],
                        ["id": "product-2", "name": "Coat", "createdAt": "2025-01-02T00:00:00.000Z"],
                    ],
                ],
            ],
            "generatedAt": "2025-01-03T00:00:00.000Z",
        ])
        let service = LiveAdminMaintenanceService(service: AdminService(apiClient: apiClient))
        let store = await MainActor.run { DuplicateProductsStore(maintenanceService: service) }

        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.duplicateCandidateCount, 2)
            XCTAssertTrue(store.selectedProductIDs.isEmpty)
        }
    }

    func testProductListDeleteRollsBackOnFailure() async {
        let product = makeAdminProduct(id: "product-1")
        let service = MockProductService(products: [product, makeAdminProduct(id: "product-2", name: "Coat")])
        let store = await MainActor.run { ProductListStore(productService: service) }

        await store.reload()
        service.deleteError = TestServiceError(message: "Delete failed")
        let success = await store.deleteProduct(product)

        XCTAssertFalse(success)
        await MainActor.run {
            XCTAssertEqual(store.products.map(\.id), ["product-1", "product-2"])
        }
    }

    func testProductListDeleteRemovesProductImmediately() async {
        let product = makeAdminProduct(id: "product-1")
        let service = MockProductService(products: [product, makeAdminProduct(id: "product-2", name: "Coat")])
        let store = await MainActor.run { ProductListStore(productService: service) }

        await store.reload()
        let success = await store.deleteProduct(product)

        XCTAssertTrue(success)
        await MainActor.run {
            XCTAssertEqual(store.products.map(\.id), ["product-2"])
        }

        await store.reload()
        await MainActor.run {
            XCTAssertEqual(store.products.map(\.id), ["product-2"])
        }
    }

    func testAdminProductReadsArchivedStatusFromBackendShape() {
        let product = AdminProduct(
            id: "product-archived",
            data: [
                "name": "Archived Dress",
                "description": "Mock description",
                "price": 149_000.0,
                "images": [],
                "sizes": ["M"],
                "stock": ["M": 1],
                "status": "archived",
                "sortOrder": 0,
            ]
        )

        XCTAssertFalse(product.isActive)
    }

    func testProductListInitialLoadFailureShowsErrorState() async {
        let service = MockProductService()
        service.fetchError = TestServiceError(message: "Product fetch failed")
        let store = await MainActor.run { ProductListStore(productService: service) }

        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.state.errorMessage, "Product fetch failed")
            XCTAssertNil(store.reloadErrorMessage)
        }
    }

    func testProductListReloadFailureKeepsLoadedProductsVisible() async {
        let service = MockProductService(products: [makeAdminProduct(id: "product-1"), makeAdminProduct(id: "product-2", name: "Coat")])
        let store = await MainActor.run { ProductListStore(productService: service) }

        await store.reload()
        service.fetchError = TestServiceError(message: "Refresh failed")
        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.products.map(\.id), ["product-1", "product-2"])
            XCTAssertTrue(store.state.hasValue)
            XCTAssertNil(store.state.errorMessage)
            XCTAssertEqual(store.reloadErrorMessage, "Refresh failed")
        }
    }

    func testCategoryMoveRollsBackOnFailure() async {
        let service = MockCategoryService(
            categories: [
                makeCategory(id: "one", sortOrder: 0),
                makeCategory(id: "two", sortOrder: 1),
                makeCategory(id: "three", sortOrder: 2),
            ]
        )
        let store = await MainActor.run { CategoryListStore(categoryService: service) }

        await store.reload()
        service.sortOrderError = TestServiceError(message: "Sort failed")
        let success = await store.moveCategories(from: IndexSet(integer: 0), to: 3)

        XCTAssertFalse(success)
        await MainActor.run {
            XCTAssertEqual(store.categories.map(\.id), ["one", "two", "three"])
        }
    }

    func testCategoryDeleteFailureKeepsLoadedCategories() async {
        let service = MockCategoryService(
            categories: [
                makeCategory(id: "one", sortOrder: 0),
                makeCategory(id: "two", sortOrder: 1),
            ]
        )
        let store = await MainActor.run { CategoryListStore(categoryService: service) }

        await store.reload()
        service.deleteError = TestServiceError(message: "Delete failed")
        let success = await store.deleteCategory(makeCategory(id: "one", sortOrder: 0))

        XCTAssertFalse(success)
        await MainActor.run {
            XCTAssertEqual(store.categories.map(\.id), ["one", "two"])
            XCTAssertNil(store.state.errorMessage)
        }
    }

    func testCategoryReloadFailureKeepsLoadedCategoriesVisible() async {
        let service = MockCategoryService(
            categories: [
                makeCategory(id: "one", sortOrder: 0),
                makeCategory(id: "two", sortOrder: 1),
            ]
        )
        let store = await MainActor.run { CategoryListStore(categoryService: service) }

        await store.reload()
        service.fetchError = TestServiceError(message: "Refresh failed")
        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.categories.map(\.id), ["one", "two"])
            XCTAssertTrue(store.state.hasValue)
            XCTAssertNil(store.state.errorMessage)
            XCTAssertEqual(store.reloadErrorMessage, "Refresh failed")
        }
    }

    @MainActor
    func testOrderAdvanceRefreshesOnlyTheChangedRow() async {
        let order = makeOrder(status: .confirmed)
        let service = MockOrderService(orders: [order, makeOrder(id: "other")])
        let store = OrderListStore(orderService: service)
        await store.loadIfNeeded()
        service.orders = [makeOrder(id: order.id, status: .shipped)]

        let success = await store.advance(order: order, to: .shipped)

        XCTAssertTrue(success)
        XCTAssertEqual(service.orderListFetchCount, 1)
        XCTAssertEqual(store.orders.first { $0.id == order.id }?.status, .shipped)
        XCTAssertTrue(store.orders.contains { $0.id == "other" })
    }

    @MainActor
    func testOrderChangeDuringListLoadSurvivesOlderSnapshot() async {
        let order = makeOrder(status: .confirmed)
        let service = MockOrderService(orders: [order, makeOrder(id: "other")])
        let store = OrderListStore(orderService: service)
        service.beforeReturningOrders = {
            service.orders = [makeOrder(id: order.id, status: .shipped)]
            await store.refreshOrder(id: order.id)
        }
        defer { service.beforeReturningOrders = nil }

        await store.loadIfNeeded()

        XCTAssertEqual(store.orders.first { $0.id == order.id }?.status, .shipped)
        XCTAssertTrue(store.orders.contains { $0.id == "other" })
        XCTAssertEqual(service.orderListFetchCount, 1)
    }

    @MainActor
    func testOlderRowResponseCannotUndoNewerListReload() async {
        let order = makeOrder(status: .confirmed)
        let service = MockOrderService(orders: [order])
        let store = OrderListStore(orderService: service)
        await store.loadIfNeeded()
        service.beforeReturningOrder = {
            service.beforeReturningOrder = nil
            service.orders = [makeOrder(id: order.id, status: .shipped)]
            await store.reload()
        }
        defer { service.beforeReturningOrder = nil }

        await store.refreshOrder(id: order.id)

        XCTAssertEqual(store.orders.first?.status, .shipped)
    }

    @MainActor
    func testRowOverlappingReloadPicksUpChangeAfterListSnapshot() async {
        let order = makeOrder(status: .confirmed)
        let service = MockOrderService(orders: [order])
        let store = OrderListStore(orderService: service)
        await store.loadIfNeeded()
        service.beforeReturningOrder = {
            service.beforeReturningOrder = nil
            await store.reload()
            service.orders = [makeOrder(id: order.id, status: .shipped)]
        }

        await store.refreshOrder(id: order.id)

        XCTAssertEqual(store.orders.first?.status, .shipped)
        XCTAssertEqual(service.orderListFetchCount, 2)
    }

    func testOrderAdvanceReloadFailureRequiresRefreshBeforeMoreActions() async {
        let order = makeOrder(status: .confirmed, paymentStatus: .paid)
        let service = MockOrderService(orders: [order])
        let store = await MainActor.run { OrderListStore(orderService: service) }
        await store.reload()
        service.fetchError = TestServiceError(message: "Refresh failed")

        let success = await store.advance(order: order, to: .shipped)

        XCTAssertFalse(success)
        XCTAssertEqual(service.updatedOrderId, order.id)
        XCTAssertEqual(service.updatedStatus, .shipped)
        await MainActor.run {
            XCTAssertEqual(store.state.errorMessage, "Refresh failed")
            XCTAssertTrue(store.orders.isEmpty)
            XCTAssertEqual(store.actionErrorMessage, "Refresh failed")
            XCTAssertTrue(store.updatingOrderIds.isEmpty)
        }

        service.fetchError = nil
        service.orders = [makeOrder(id: order.id, status: .shipped, paymentStatus: .paid)]
        await store.reload()
        await MainActor.run {
            XCTAssertEqual(store.orders.first?.status, .shipped)
            XCTAssertNil(store.state.errorMessage)
        }
    }

    func testOrderListRefreshFailureKeepsUnchangedRows() async {
        let order = makeOrder(status: .confirmed, paymentStatus: .paid)
        let service = MockOrderService(orders: [order])
        let store = await MainActor.run { OrderListStore(orderService: service) }
        await store.reload()
        service.fetchError = TestServiceError(message: "Refresh failed")
        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.orders.map(\.id), [order.id])
            XCTAssertNil(store.state.errorMessage)
            XCTAssertEqual(store.reloadErrorMessage, "Refresh failed")
        }
    }

    func testOrderDetailUpdateStatusUpdatesCurrentStatus() async {
        let order = makeOrder()
        let service = MockOrderService(orders: [order])
        let store = await MainActor.run { OrderDetailStore(order: order, orderService: service) }

        let success = await store.updateStatus(for: order, to: .processing)

        XCTAssertTrue(success)
        XCTAssertEqual(service.updatedOrderId, "order-1")
        XCTAssertEqual(service.updatedStatus, .processing)
        await MainActor.run {
            XCTAssertEqual(store.currentStatus, .processing)
        }
    }

    func testOrderDetailUpdatePaymentStatusUpdatesCurrentPaymentStatus() async {
        let order = makeOrder(paymentStatus: .pending)
        let service = MockOrderService(orders: [order])
        let store = await MainActor.run { OrderDetailStore(order: order, orderService: service) }

        let success = await store.updatePaymentStatus(for: order, to: .paid)

        XCTAssertTrue(success)
        XCTAssertEqual(service.updatedPaymentOrderId, "order-1")
        XCTAssertEqual(service.updatedPaymentStatus, .paid)
        await MainActor.run {
            XCTAssertEqual(store.currentPaymentStatus, .paid)
        }
    }

    func testDeliveredRefundUsesReturnedFulfillmentAndPaymentState() async {
        for paymentStatus in [PaymentStatus.refunded, .paid] {
            let order = makeOrder(status: .delivered, paymentStatus: .paid)
            let service = MockOrderService(orders: [order])
            service.paymentUpdateResult = makeOrder(status: .delivered, paymentStatus: paymentStatus)
            let store = await MainActor.run { OrderDetailStore(order: order, orderService: service) }
            let created = await store.createRefundRequest(for: order, input: AdminRefundRequestInput(
                orderId: order.id, reason: "Return", amount: Int(order.total), externalReference: "LOCAL-REFUND"
            ))
            XCTAssertTrue(created)

            let success = await store.updatePaymentStatus(for: order, to: .refunded)

            XCTAssertTrue(success)
            XCTAssertEqual(service.updatedPaymentStatus, .refunded)
            await MainActor.run {
                XCTAssertEqual(store.currentStatus, .delivered)
                XCTAssertEqual(store.currentPaymentStatus, paymentStatus)
                XCTAssertNil(store.errorMessage)
            }
        }
    }

    func testOrderDetailCreateRefundRequestStoresRequest() async {
        let order = makeOrder(paymentStatus: .paid)
        let service = MockOrderService(orders: [order])
        let store = await MainActor.run { OrderDetailStore(order: order, orderService: service) }
        let input = AdminRefundRequestInput(
            orderId: "order-1",
            reason: "Customer returned item",
            notes: "Seal was damaged",
            amount: 149_000,
            externalReference: "refund-123"
        )

        let success = await store.createRefundRequest(for: order, input: input)

        XCTAssertTrue(success)
        XCTAssertEqual(service.createdRefundRequest?.orderId, "order-1")
        await MainActor.run {
            XCTAssertEqual(store.refundRequest?.status, "requested")
            XCTAssertEqual(store.refundRequest?.externalReference, "refund-123")
        }
    }

    func testMaintenanceToolsStoreRejectsConcurrentRuns() async throws {
        let service = MockMaintenanceService()
        service.reindexImplementation = {
            try await Task.sleep(nanoseconds: 200_000_000)
            return AdminSearchReindexResult(indexed: 12)
        }
        let store = await MainActor.run { MaintenanceToolsStore(maintenanceService: service) }

        let firstTask = Task {
            try await store.run(.reindexSearch)
        }

        try await Task.sleep(nanoseconds: 50_000_000)

        do {
            _ = try await store.run(.syncDeliveryMetadata)
            XCTFail("Expected concurrent maintenance action to be rejected")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Өмнөх үйлдэл дуусаагүй байна")
        }

        let firstResult = try await firstTask.value
        XCTAssertEqual(firstResult, "12 бүтээгдэхүүнийг хайлтад дахин индексэллээ")
    }

    func testOperationsNotificationStoreClearsPreviousSuccessOnFailure() async {
        let service = MockOperationsService()
        service.sendNotificationResult = .success(
            AdminNotificationSendResult(
                id: "notification-1",
                userId: "user-1",
                type: .system,
                title: "Title",
                body: "Body",
                createdAt: Date(timeIntervalSince1970: 0),
                successCount: 1,
                failureCount: 0,
                skippedByPreference: false
            )
        )
        let store = await MainActor.run { SendNotificationStore(operationsService: service) }

        await MainActor.run {
            store.input.userId = "user-1"
            store.input.title = "Title"
            store.input.body = "Body"
        }
        let firstAttempt = await store.send()
        XCTAssertTrue(firstAttempt)

        service.sendNotificationResult = .failure(TestServiceError(message: "Send failed"))
        let secondAttempt = await store.send()

        XCTAssertFalse(secondAttempt)
        await MainActor.run {
            XCTAssertNil(store.lastResult)
            XCTAssertEqual(store.errorMessage, "Send failed")
        }
    }

    func testUserDetailLoadsSummaryAndUpdatesRole() async {
        let user = makeUser(role: .staff)
        let service = MockUserService(
            users: [user],
            summary: UserOrderSummary(orderCount: 3, totalSpent: 450_000, latestOrderAt: Date(timeIntervalSince1970: 100))
        )
        let store = await MainActor.run { UserDetailStore(user: user, userService: service) }

        await store.loadOrderSummary(for: user)
        let success = await store.updateRole(for: user, to: .admin)

        XCTAssertTrue(success)
        XCTAssertEqual(service.updatedUserId, "user-1")
        XCTAssertEqual(service.updatedRole, .admin)
        await MainActor.run {
            XCTAssertEqual(store.currentRole, .admin)
            XCTAssertEqual(store.orderSummaryState.value?.orderCount, 3)
            XCTAssertEqual(store.orderSummaryState.value?.totalSpent, 450_000)
        }
    }

    func testHomeContentStoreLoadsAndSavesSettings() async {
        let campaignService = MockCampaignService(
            campaigns: [makeCampaign(id: "hero-1")],
            homeSettings: HomeSettings(
                featuredHeader: "Онцлох",
                featuredProductIds: ["product-1"],
                featuredLinkMode: .custom,
                featuredHeroCampaignId: "hero-1",
                featuredCustomCategoryId: "dresses"
            )
        )
        let categoryService = MockCategoryService(categories: [makeCategory()])
        let productService = MockProductService(products: [makeAdminProduct(id: "product-1"), makeAdminProduct(id: "product-2", name: "Coat")])
        let store = await MainActor.run {
            HomeContentStore(
                campaignService: campaignService,
                categoryService: categoryService,
                productService: productService
            )
        }

        await store.reload()
        await MainActor.run {
            XCTAssertEqual(store.draft.featuredHeader, "Онцлох")
            XCTAssertEqual(store.draft.featuredProductIds, ["product-1"])
            store.toggleFeaturedProduct("product-2")
            store.draft.featuredHeader = "Шинэ"
        }

        let success = await store.save()

        XCTAssertTrue(success)
        XCTAssertEqual(campaignService.savedHomeSettings?.featuredHeader, "Шинэ")
        XCTAssertEqual(campaignService.savedHomeSettings?.featuredProductIds, ["product-1", "product-2"])
        XCTAssertEqual(campaignService.savedHomeSettings?.featuredHeroCampaignId, "hero-1")
    }

    func testCampaignMoveRollsBackOnFailure() async {
        let service = MockCampaignService(
            campaigns: [
                makeCampaign(id: "one", sortOrder: 0),
                makeCampaign(id: "two", sortOrder: 1),
                makeCampaign(id: "three", sortOrder: 2),
            ]
        )
        let store = await MainActor.run { CampaignListStore(campaignService: service) }

        await store.reload()
        service.sortOrderError = TestServiceError(message: "Campaign sort failed")
        let success = await store.moveCampaigns(from: IndexSet(integer: 0), to: 3)

        XCTAssertFalse(success)
        await MainActor.run {
            XCTAssertEqual(store.campaigns.map(\.id), ["one", "two", "three"])
        }
    }

    func testCampaignDeleteFailureKeepsLoadedCampaigns() async {
        let service = MockCampaignService(
            campaigns: [
                makeCampaign(id: "one", sortOrder: 0),
                makeCampaign(id: "two", sortOrder: 1),
            ]
        )
        let store = await MainActor.run { CampaignListStore(campaignService: service) }

        await store.reload()
        service.deleteError = TestServiceError(message: "Delete failed")
        let success = await store.deleteCampaign(makeCampaign(id: "one", sortOrder: 0))

        XCTAssertFalse(success)
        await MainActor.run {
            XCTAssertEqual(store.campaigns.map(\.id), ["one", "two"])
            XCTAssertNil(store.state.errorMessage)
        }
    }

    func testHomeContentReloadFailureKeepsLoadedDataAndDraft() async {
        let campaignService = MockCampaignService(
            campaigns: [makeCampaign(id: "hero-1")],
            homeSettings: HomeSettings(
                featuredHeader: "Онцлох",
                featuredProductIds: ["product-1"],
                featuredLinkMode: .custom,
                featuredHeroCampaignId: "hero-1",
                featuredCustomCategoryId: "dresses"
            )
        )
        let categoryService = MockCategoryService(categories: [makeCategory(id: "dresses")])
        let productService = MockProductService(products: [makeAdminProduct(id: "product-1"), makeAdminProduct(id: "product-2", name: "Coat")])
        let store = await MainActor.run {
            HomeContentStore(
                campaignService: campaignService,
                categoryService: categoryService,
                productService: productService
            )
        }

        await store.reload()
        await MainActor.run {
            store.draft.featuredHeader = "Шинэ"
            store.toggleFeaturedProduct("product-2")
        }

        campaignService.fetchError = TestServiceError(message: "Refresh failed")
        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.campaigns.map(\.id), ["hero-1"])
            XCTAssertEqual(store.categories.map(\.id), ["dresses"])
            XCTAssertEqual(store.products.map(\.id), ["product-1", "product-2"])
            XCTAssertEqual(store.draft.featuredHeader, "Шинэ")
            XCTAssertEqual(store.draft.featuredProductIds, ["product-1", "product-2"])
            XCTAssertTrue(store.loadState.hasValue)
            XCTAssertNil(store.loadState.errorMessage)
            XCTAssertEqual(store.reloadErrorMessage, "Refresh failed")
        }
    }

    func testDashboardReloadFailureKeepsLoadedSnapshotVisible() async throws {
        let apiClient = StoreTestAPIClient()
        apiClient.register(.get, path: "/v1/admin/dashboard", payload: dashboardStorePayload())
        let overview = try await LiveAdminDashboardService(service: AdminService(apiClient: apiClient)).fetchDashboardOverview()
        let service = MockDashboardService(overview: overview)
        let store = await MainActor.run { DashboardStore(dashboardService: service) }

        await store.reload()
        service.fetchError = TestServiceError(message: "Dashboard refresh failed")
        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.snapshot?.overview.activeProducts, 12)
            XCTAssertTrue(store.state.hasValue)
            XCTAssertNil(store.state.errorMessage)
            XCTAssertEqual(store.reloadErrorMessage, "Dashboard refresh failed")
        }
    }

    func testReviewListReloadFailureSetsErrorState() async {
        let store = await MainActor.run { ReviewListStore(feedbackService: FailingFeedbackService()) }

        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.state.errorMessage, "Review fetch failed")
        }
    }
}

private final class FailingFeedbackService: AdminFeedbackServicing, @unchecked Sendable {
    func fetchFeedback(type: String?, userId: String?, limit: Int) async throws -> AdminFeedbackListResponse {
        throw TestServiceError(message: "Feedback fetch failed")
    }

    func fetchReviews(status: String?, limit: Int) async throws -> [AdminReviewRecord] {
        throw TestServiceError(message: "Review fetch failed")
    }

    func moderateReview(reviewId: String, status: String) async throws -> AdminReviewRecord {
        throw TestServiceError(message: "Moderation failed")
    }
}

private final class MockDashboardService: AdminDashboardServicing, @unchecked Sendable {
    let overview: AdminDashboardOverview
    var fetchError: Error?

    init(overview: AdminDashboardOverview) {
        self.overview = overview
    }

    func fetchDashboardOverview() async throws -> AdminDashboardOverview {
        if let fetchError { throw fetchError }
        return overview
    }
}

private final class StoreTestAPIClient: APIClientProtocol, @unchecked Sendable {
    struct RequestRecord {
        let path: String
        let method: HTTPMethod
        let queryItems: [URLQueryItem]?
        let encodedBody: [String: Any]?
    }

    private struct RouteKey: Hashable {
        let method: HTTPMethod
        let path: String
    }

    private var responses: [RouteKey: Any] = [:]
    private(set) var requests: [RequestRecord] = []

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
        let encodedBody = try body.map(Self.encodeBody)
        requests.append(RequestRecord(path: path, method: method, queryItems: queryItems, encodedBody: encodedBody))

        guard let payload = responses[RouteKey(method: method, path: path)] else {
            throw TestServiceError(message: "Missing response for \(method.rawValue) \(path)")
        }

        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }

    private static func encodeBody(_ body: any Encodable) throws -> [String: Any] {
        let data = try JSONEncoder.backendEncoder.encode(StoreAnyEncodableWrapper(value: body))
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let dictionary = json as? [String: Any] else {
            throw TestServiceError(message: "Invalid encoded body")
        }
        return dictionary
    }
}

private struct StoreAnyEncodableWrapper: Encodable {
    let value: any Encodable

    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

private func reviewPayload(id: String, status: String) -> [String: Any] {
    [
        "id": id,
        "productId": "product-1",
        "userId": "user-1",
        "userName": "Test User",
        "rating": 5,
        "title": "Great",
        "comment": "Loved it",
        "status": status,
        "isVerifiedPurchase": true,
        "createdAt": "2025-01-01T00:00:00.000Z",
        "updatedAt": "2025-01-01T00:00:00.000Z",
    ]
}

private func dashboardStorePayload() -> [String: Any] {
    [
        "activeProducts": 12,
        "draftProducts": 3,
        "archivedProducts": 2,
        "ordersByStatus": [
            "pending": 4,
            "confirmed": 5,
            "processing": 2,
            "shipped": 6,
            "delivered": 18,
            "cancelled": 1,
        ],
        "paymentsByStatus": [
            "pending": 2,
            "awaiting_payment": 3,
            "paid": 20,
            "expired": 1,
            "failed": 0,
            "refunded": 1,
        ],
        "deliveriesByStatus": [
            "pending": 1,
            "queued": 1,
            "sent": 2,
            "delivered": 16,
            "failed_retryable": 1,
            "failed_terminal": 0,
            "cancelled": 0,
        ],
        "revenue": [
            "gross": 4_500_000,
            "paid": 4_100_000,
            "refunded": 120_000,
        ],
        "reviews": [
            "pending": 3,
            "approved": 14,
            "rejected": 2,
        ],
        "feedback": [
            "total": 11,
            "bugs": 2,
            "featureRequests": 3,
            "general": 4,
            "npsResponses": 7,
            "npsScore": 43,
        ],
    ]
}
