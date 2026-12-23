import Foundation
import REFLEXCore
@testable import REFLEXAdmin

struct TestServiceError: LocalizedError, Sendable {
    let message: String

    var errorDescription: String? {
        message
    }
}

func makeAdminProduct(
    id: String = "product-1",
    name: String = "Summer Dress",
    price: Double = 149_000,
    salePrice: Double? = 99_000,
    images: [String] = ["https://example.com/product.jpg"],
    sizes: [String] = ["S", "M"],
    stock: [String: Int] = ["S": 2, "M": 4],
    categoryId: String? = "dresses",
    isFeatured: Bool = false,
    isNewArrival: Bool = false,
    isActive: Bool = true,
    externalURL: String? = nil,
    sortOrder: Int = 0
) -> AdminProduct {
    AdminProduct(
        id: id,
        data: [
            "name": name,
            "description": "Mock description",
            "price": price,
            "salePrice": salePrice as Any,
            "images": images,
            "sizes": sizes,
            "stock": stock,
            "categoryId": categoryId as Any,
            "featured": isFeatured,
            "isNew": isNewArrival,
            "status": isActive ? "active" : "archived",
            "active": isActive,
            "externalUrl": externalURL as Any,
            "sortOrder": sortOrder,
        ]
    )
}

func makeCategory(
    id: String = "dresses",
    name: String = "Даашинз",
    icon: String? = "sparkles",
    imageURL: String? = nil,
    sortOrder: Int = 0
) -> REFLEXCore.Category {
    REFLEXCore.Category(id: id, name: name, icon: icon, imageURL: imageURL, sortOrder: sortOrder)
}

func makeCampaign(
    id: String = "campaign-1",
    title: String = "Spring Sale",
    imageURL: String? = "https://example.com/campaign.jpg",
    ctaText: String = "ҮЗЭХ",
    linkType: CampaignLinkType = .category,
    linkId: String? = "dresses",
    externalURL: String? = nil,
    isActive: Bool = true,
    sortOrder: Int = 0
) -> AdminCampaign {
    AdminCampaign(
        id: id,
        data: [
            "title": title,
            "subtitle": "Mock subtitle",
            "imageURL": imageURL as Any,
            "ctaText": ctaText,
            "linkType": linkType.rawValue,
            "linkId": linkId as Any,
            "externalUrl": externalURL as Any,
            "isActive": isActive,
            "sortOrder": sortOrder,
        ]
    )
}

func makeOrder(
    id: String = "order-1",
    phone: String = "99112233",
    status: OrderStatus = .pending,
    paymentStatus: PaymentStatus = .paid,
    preorder: Bool = false
) -> AdminOrder {
    AdminOrder(
        id: id,
        data: [
            "phone": phone,
            "address": "Ulaanbaatar",
            "items": [
                [
                    "productId": "product-1",
                    "productName": "Summer Dress",
                    "size": "M",
                    "quantity": 1,
                    "price": 149_000.0,
                    "preorder": preorder,
                ],
            ],
            "total": 149_000.0,
            "status": status.rawValue,
            "paymentMethod": "qpay",
            "paymentStatus": paymentStatus.rawValue,
        ]
    )
}

func makeUser(
    id: String = "user-1",
    role: UserRole = .staff,
    phone: String? = "99112233"
) -> User {
    User(
        id: id,
        phone: phone,
        email: "user@example.com",
        fullName: "Test User",
        role: role,
        createdAt: Date(timeIntervalSince1970: 0)
    )
}

final class MockOTPClient: AdminOTPAuthenticating, @unchecked Sendable {
    var sendResult: Result<String, Error> = .success("verification-id")
    var verifyResult: Result<String, Error> = .success("user-1")
    private(set) var sentPhones: [String] = []
    private(set) var verificationIDs: [String] = []
    private(set) var codes: [String] = []

    func sendOTP(phone: String) async throws -> String {
        sentPhones.append(phone)
        return try sendResult.get()
    }

    func verifyOTP(verificationID: String, code: String) async throws -> String {
        verificationIDs.append(verificationID)
        codes.append(code)
        return try verifyResult.get()
    }
}

final class MockProductService: AdminProductServicing, @unchecked Sendable {
    var products: [AdminProduct]
    var fetchError: Error?
    var createResult: Result<String, Error> = .success("created-product")
    var updateError: Error?
    var deleteError: Error?
    private(set) var deletedIds: [String] = []

    init(products: [AdminProduct] = []) {
        self.products = products
    }

    func fetchAllProducts() async throws -> [AdminProduct] {
        if let fetchError { throw fetchError }
        return products
    }

    func createProduct(_ input: ProductInput) async throws -> String {
        try createResult.get()
    }

    func updateProduct(id: String, _ input: ProductInput) async throws {
        if let updateError { throw updateError }
    }

    func deleteProduct(id: String) async throws {
        if let deleteError { throw deleteError }
        deletedIds.append(id)
        products.removeAll { $0.id == id }
    }
}

final class MockCategoryService: AdminCategoryServicing, @unchecked Sendable {
    var categories: [REFLEXCore.Category]
    var fetchError: Error?
    var deleteError: Error?
    var sortOrderError: Error?

    init(categories: [REFLEXCore.Category] = []) {
        self.categories = categories
    }

    func fetchAllCategories() async throws -> [REFLEXCore.Category] {
        if let fetchError { throw fetchError }
        return categories
    }

    func createCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        categories.append(REFLEXCore.Category(id: id, name: name, icon: icon, imageURL: imageURL, sortOrder: sortOrder))
    }

    func updateCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        categories.removeAll { $0.id == id }
        categories.append(REFLEXCore.Category(id: id, name: name, icon: icon, imageURL: imageURL, sortOrder: sortOrder))
    }

    func deleteCategory(id: String) async throws {
        if let deleteError { throw deleteError }
        categories.removeAll { $0.id == id }
    }

    func updateCategorySortOrders(_ categories: [REFLEXCore.Category]) async throws {
        if let sortOrderError { throw sortOrderError }
        self.categories = categories
    }
}

final class MockCampaignService: AdminCampaignServicing, @unchecked Sendable {
    var campaigns: [AdminCampaign]
    var homeSettings: HomeSettings
    var fetchError: Error?
    var deleteError: Error?
    var sortOrderError: Error?
    var saveError: Error?
    private(set) var savedHomeSettings: HomeSettings?

    init(campaigns: [AdminCampaign] = [], homeSettings: HomeSettings = .default) {
        self.campaigns = campaigns
        self.homeSettings = homeSettings
    }

    func fetchAllCampaigns() async throws -> [AdminCampaign] {
        if let fetchError { throw fetchError }
        return campaigns
    }

    func createCampaign(_ input: CampaignInput) async throws -> String {
        "created-campaign"
    }

    func updateCampaign(id: String, _ input: CampaignInput) async throws {}

    func deleteCampaign(id: String) async throws {
        if let deleteError { throw deleteError }
        campaigns.removeAll { $0.id == id }
    }

    func updateCampaignSortOrders(_ campaigns: [AdminCampaign]) async throws {
        if let sortOrderError { throw sortOrderError }
        self.campaigns = campaigns
    }

    func fetchHomeSettings() async throws -> HomeSettings {
        homeSettings
    }

    func saveHomeSettings(_ settings: HomeSettings) async throws {
        if let saveError { throw saveError }
        savedHomeSettings = settings
        homeSettings = settings
    }
}

final class MockOrderService: AdminOrderServicing, @unchecked Sendable {
    var orders: [AdminOrder]
    var fetchError: Error?
    var updateError: Error?
    var paymentUpdateError: Error?
    var refundRequestError: Error?
    var paymentUpdateResult: AdminOrder?
    private(set) var updatedOrderId: String?
    private(set) var updatedStatus: OrderStatus?
    private(set) var updatedPaymentOrderId: String?
    private(set) var updatedPaymentStatus: PaymentStatus?
    private(set) var createdRefundRequest: AdminRefundRequestInput?
    private(set) var orderListFetchCount = 0
    var beforeReturningOrders: (() async -> Void)?
    var beforeReturningOrder: (() async -> Void)?

    init(orders: [AdminOrder] = []) {
        self.orders = orders
    }

    func fetchAllOrders() async throws -> [AdminOrder] {
        orderListFetchCount += 1
        if let fetchError { throw fetchError }
        let snapshot = orders
        await beforeReturningOrders?()
        return snapshot
    }

    func fetchOrder(id: String) async throws -> AdminOrder? {
        if let fetchError { throw fetchError }
        let snapshot = orders.first(where: { $0.id == id })
        await beforeReturningOrder?()
        return snapshot
    }

    func updateOrderStatus(orderId: String, status: OrderStatus) async throws {
        updatedOrderId = orderId
        updatedStatus = status
        if let updateError { throw updateError }
    }

    func updateOrderPaymentStatus(orderId: String, paymentStatus: PaymentStatus) async throws -> AdminOrder {
        updatedPaymentOrderId = orderId
        updatedPaymentStatus = paymentStatus
        if let paymentUpdateError { throw paymentUpdateError }
        if let paymentUpdateResult { return paymentUpdateResult }
        // Default fixture models a full refund before dispatch.
        let existing = orders.first(where: { $0.id == orderId })
        return makeOrder(
            id: orderId,
            phone: existing?.phone ?? "99112233",
            status: paymentStatus == .refunded ? .cancelled : (existing?.status ?? .pending),
            paymentStatus: paymentStatus
        )
    }

    func createRefundRequest(_ input: AdminRefundRequestInput) async throws -> AdminRefundRequest {
        createdRefundRequest = input
        if let refundRequestError { throw refundRequestError }
        return AdminRefundRequest(
            orderId: input.orderId,
            requestedBy: "admin-1",
            reason: input.reason,
            notes: input.notes,
            amount: Double(input.amount),
            externalReference: input.externalReference,
            status: "requested",
            createdAt: Date(timeIntervalSince1970: 100),
            confirmedAt: nil
        )
    }
}

final class MockUserService: AdminUserServicing, @unchecked Sendable {
    var users: [User]
    var summary: UserOrderSummary
    var fetchError: Error?
    var updateError: Error?
    var summaryError: Error?
    private(set) var updatedUserId: String?
    private(set) var updatedRole: UserRole?

    init(users: [User] = [], summary: UserOrderSummary = UserOrderSummary(orderCount: 0, totalSpent: 0, latestOrderAt: nil)) {
        self.users = users
        self.summary = summary
    }

    func fetchAllUsers() async throws -> [User] {
        if let fetchError { throw fetchError }
        return users
    }

    func updateUserRole(userId: String, role: UserRole) async throws {
        updatedUserId = userId
        updatedRole = role
        if let updateError { throw updateError }
    }

    func setSalesAccess(userId: String, canRecordSales: Bool) async throws {
        if let updateError { throw updateError }
    }

    func fetchUserOrderSummary(userId: String, phone: String?) async throws -> UserOrderSummary {
        if let summaryError { throw summaryError }
        return summary
    }
}

final class MockNotificationService: AdminNotificationServicing, @unchecked Sendable {
    var sendResult: Result<AdminNotificationDispatchResult, Error>
    private(set) var sentInputs: [AdminNotificationInput] = []

    init(
        sendResult: Result<AdminNotificationDispatchResult, Error> = .success(
            AdminNotificationDispatchResult(
                notification: NotificationRecord(
                    id: "notification-1",
                    userId: "user-1",
                    type: .system,
                    title: "Test",
                    body: "Body",
                    payload: [:],
                    isRead: false,
                    createdAt: Date(timeIntervalSince1970: 0)
                ),
                successCount: 1,
                failureCount: 0,
                skippedByPreference: false
            )
        )
    ) {
        self.sendResult = sendResult
    }

    func sendNotification(_ input: AdminNotificationInput) async throws -> AdminNotificationDispatchResult {
        sentInputs.append(input)
        return try sendResult.get()
    }
}

final class MockMaintenanceService: AdminMaintenanceServicing, @unchecked Sendable {
    var reindexResult = AdminSearchReindexResult(indexed: 0)
    var deleteDuplicatesResult = DeleteDuplicateProductsResult(deleted: 0, storageObjectsDeleted: 0)
    var syncResult = AdminDeliveryMetadataSyncResult(districtsSynced: 0, khoroosSynced: 0)
    var reconcileResult = AdminPaymentReconciliationResult(checked: 0, finalized: 0)

    var reindexImplementation: (@Sendable () async throws -> AdminSearchReindexResult)?
    var duplicateReportImplementation: (@Sendable () async throws -> DuplicateProductReport)?
    var deleteDuplicatesImplementation: (@Sendable ([String], Bool) async throws -> DeleteDuplicateProductsResult)?
    var syncImplementation: (@Sendable () async throws -> AdminDeliveryMetadataSyncResult)?
    var reconcileImplementation: (@Sendable () async throws -> AdminPaymentReconciliationResult)?

    func reindexSearch() async throws -> AdminSearchReindexResult {
        if let reindexImplementation {
            return try await reindexImplementation()
        }
        return reindexResult
    }

    func fetchDuplicateProductReport() async throws -> DuplicateProductReport {
        if let duplicateReportImplementation {
            return try await duplicateReportImplementation()
        }
        fatalError("MockMaintenanceService.duplicateReportImplementation must be set before use")
    }

    func deleteDuplicateProducts(productIDs: [String], deleteStorageObjects: Bool) async throws -> DeleteDuplicateProductsResult {
        if let deleteDuplicatesImplementation {
            return try await deleteDuplicatesImplementation(productIDs, deleteStorageObjects)
        }
        return deleteDuplicatesResult
    }

    func syncDeliveryMetadata() async throws -> AdminDeliveryMetadataSyncResult {
        if let syncImplementation {
            return try await syncImplementation()
        }
        return syncResult
    }

    func reconcilePayments() async throws -> AdminPaymentReconciliationResult {
        if let reconcileImplementation {
            return try await reconcileImplementation()
        }
        return reconcileResult
    }

    func syncSalesSheet() async throws -> SalesSheetSyncResult {
        throw TestServiceError(message: "Sales sheet is not used in these tests")
    }
}

final class MockOperationsService: AdminOperationsServicing, @unchecked Sendable {
    var auditLogs: [AdminAuditLogRecord] = []
    var mobileConfig = AdminMobileAppConfig(
        minimumAppVersion: "1.0.0",
        latestAppVersion: "1.0.0",
        forceUpdate: false,
        algoliaAppId: "app",
        algoliaSearchApiKey: "key",
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )
    var sendNotificationResult = Result<AdminNotificationSendResult, Error>.success(
        AdminNotificationSendResult(
            id: "notification-1",
            userId: "user-1",
            type: .system,
            title: "Test",
            body: "Body",
            createdAt: Date(timeIntervalSince1970: 0),
            successCount: 1,
            failureCount: 0,
            skippedByPreference: false
        )
    )
    var seedResult = AdminSeedJobResult(
        categoriesUpserted: 0,
        productsUpserted: 0,
        campaignsUpserted: 0,
        deliveryMetadataSynced: 0,
        bootstrapAdminsUpdated: 0,
        reindexedProducts: 0,
        startedAt: Date(timeIntervalSince1970: 0),
        completedAt: Date(timeIntervalSince1970: 0)
    )
    private(set) var sentNotificationInputs: [AdminNotificationSendInput] = []

    func fetchAuditLogs(actorUid: String?, targetType: String?, limit: Int) async throws -> [AdminAuditLogRecord] {
        auditLogs
    }

    func fetchMobileAppConfig() async throws -> AdminMobileAppConfig {
        mobileConfig
    }

    func updateMobileAppConfig(_ config: AdminMobileAppConfigInput) async throws -> AdminMobileAppConfig {
        mobileConfig = AdminMobileAppConfig(
            minimumAppVersion: config.minimumAppVersion,
            latestAppVersion: config.latestAppVersion,
            forceUpdate: config.forceUpdate,
            algoliaAppId: config.algoliaAppId,
            algoliaSearchApiKey: config.algoliaSearchApiKey,
            createdAt: mobileConfig.createdAt,
            updatedAt: Date(timeIntervalSince1970: 1)
        )
        return mobileConfig
    }

    func sendNotification(_ input: AdminNotificationSendInput) async throws -> AdminNotificationSendResult {
        sentNotificationInputs.append(input)
        return try sendNotificationResult.get()
    }

    func applySeedManifest(json: String) async throws -> AdminSeedJobResult {
        seedResult
    }
}
