import Foundation
import REFLEXCore

protocol AdminDashboardServicing: Sendable {
    func fetchDashboardOverview() async throws -> AdminDashboardOverview
}

protocol AdminMaintenanceServicing: Sendable {
    func reindexSearch() async throws -> AdminSearchReindexResult
    func fetchDuplicateProductReport() async throws -> DuplicateProductReport
    func deleteDuplicateProducts(productIDs: [String], deleteStorageObjects: Bool) async throws -> DeleteDuplicateProductsResult
    func syncDeliveryMetadata() async throws -> AdminDeliveryMetadataSyncResult
    func reconcilePayments() async throws -> AdminPaymentReconciliationResult
    func syncSalesSheet() async throws -> SalesSheetSyncResult
}

protocol AdminFeedbackServicing: Sendable {
    func fetchFeedback(type: String?, userId: String?, limit: Int) async throws -> AdminFeedbackListResponse
    func fetchReviews(status: String?, limit: Int) async throws -> [AdminReviewRecord]
    func moderateReview(reviewId: String, status: String) async throws -> AdminReviewRecord
}

protocol AdminOperationsServicing: Sendable {
    func fetchAuditLogs(actorUid: String?, targetType: String?, limit: Int) async throws -> [AdminAuditLogRecord]
    func fetchMobileAppConfig() async throws -> AdminMobileAppConfig
    func updateMobileAppConfig(_ config: AdminMobileAppConfigInput) async throws -> AdminMobileAppConfig
    func sendNotification(_ input: AdminNotificationSendInput) async throws -> AdminNotificationSendResult
    func applySeedManifest(json: String) async throws -> AdminSeedJobResult
}

protocol AdminProductServicing: Sendable {
    func fetchAllProducts() async throws -> [AdminProduct]
    func createProduct(_ input: ProductInput) async throws -> String
    func updateProduct(id: String, _ input: ProductInput) async throws
    func deleteProduct(id: String) async throws
}

protocol AdminCategoryServicing: Sendable {
    func fetchAllCategories() async throws -> [REFLEXCore.Category]
    func createCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws
    func updateCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws
    func deleteCategory(id: String) async throws
    func updateCategorySortOrders(_ categories: [REFLEXCore.Category]) async throws
}

protocol AdminCampaignServicing: Sendable {
    func fetchAllCampaigns() async throws -> [AdminCampaign]
    func createCampaign(_ input: CampaignInput) async throws -> String
    func updateCampaign(id: String, _ input: CampaignInput) async throws
    func deleteCampaign(id: String) async throws
    func updateCampaignSortOrders(_ campaigns: [AdminCampaign]) async throws
    func fetchHomeSettings() async throws -> HomeSettings
    func saveHomeSettings(_ settings: HomeSettings) async throws
}

protocol AdminOrderServicing: Sendable {
    func fetchAllOrders() async throws -> [AdminOrder]
    func fetchOrder(id: String) async throws -> AdminOrder?
    func updateOrderStatus(orderId: String, status: OrderStatus) async throws
    /// Returns the server's fulfillment, payment and refund state after settlement.
    func updateOrderPaymentStatus(orderId: String, paymentStatus: PaymentStatus) async throws -> AdminOrder
    func createRefundRequest(_ input: AdminRefundRequestInput) async throws -> AdminRefundRequest
}

protocol AdminUserServicing: Sendable {
    func fetchAllUsers() async throws -> [User]
    func updateUserRole(userId: String, role: UserRole) async throws
    func setSalesAccess(userId: String, canRecordSales: Bool) async throws
    func fetchUserOrderSummary(userId: String, phone: String?) async throws -> UserOrderSummary
}

protocol AdminNotificationServicing: Sendable {
    func sendNotification(_ input: AdminNotificationInput) async throws -> AdminNotificationDispatchResult
}

struct LiveAdminDashboardService: AdminDashboardServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchDashboardOverview() async throws -> AdminDashboardOverview {
        try await service.fetchDashboardOverview()
    }
}

struct LiveAdminMaintenanceService: AdminMaintenanceServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func reindexSearch() async throws -> AdminSearchReindexResult {
        try await service.reindexSearch()
    }

    func fetchDuplicateProductReport() async throws -> DuplicateProductReport {
        try await service.fetchDuplicateProductReport()
    }

    func deleteDuplicateProducts(productIDs: [String], deleteStorageObjects: Bool) async throws -> DeleteDuplicateProductsResult {
        try await service.deleteDuplicateProducts(productIDs: productIDs, deleteStorageObjects: deleteStorageObjects)
    }

    func syncDeliveryMetadata() async throws -> AdminDeliveryMetadataSyncResult {
        try await service.syncDeliveryMetadata()
    }

    func reconcilePayments() async throws -> AdminPaymentReconciliationResult {
        try await service.reconcilePayments()
    }

    func syncSalesSheet() async throws -> SalesSheetSyncResult {
        try await ManualSaleService().syncSalesSheet()
    }
}

struct LiveAdminFeedbackService: AdminFeedbackServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchFeedback(type: String?, userId: String?, limit: Int) async throws -> AdminFeedbackListResponse {
        try await service.fetchFeedback(type: type, userId: userId, limit: limit)
    }

    func fetchReviews(status: String?, limit: Int) async throws -> [AdminReviewRecord] {
        try await service.fetchReviews(status: status, limit: limit)
    }

    func moderateReview(reviewId: String, status: String) async throws -> AdminReviewRecord {
        try await service.moderateReview(reviewId: reviewId, status: status)
    }
}

struct LiveAdminOperationsService: AdminOperationsServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAuditLogs(actorUid: String?, targetType: String?, limit: Int) async throws -> [AdminAuditLogRecord] {
        try await service.fetchAuditLogs(actorUid: actorUid, targetType: targetType, limit: limit)
    }

    func fetchMobileAppConfig() async throws -> AdminMobileAppConfig {
        try await service.fetchMobileAppConfig()
    }

    func updateMobileAppConfig(_ config: AdminMobileAppConfigInput) async throws -> AdminMobileAppConfig {
        try await service.updateMobileAppConfig(config)
    }

    func sendNotification(_ input: AdminNotificationSendInput) async throws -> AdminNotificationSendResult {
        try await service.sendNotification(input)
    }

    func applySeedManifest(json: String) async throws -> AdminSeedJobResult {
        try await service.applySeedManifest(json: json)
    }
}

struct LiveAdminProductService: AdminProductServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAllProducts() async throws -> [AdminProduct] {
        try await service.fetchAllProducts()
    }

    func createProduct(_ input: ProductInput) async throws -> String {
        try await service.createProduct(input)
    }

    func updateProduct(id: String, _ input: ProductInput) async throws {
        try await service.updateProduct(id: id, input)
    }

    func deleteProduct(id: String) async throws {
        try await service.deleteProduct(id: id)
    }
}

struct LiveAdminCategoryService: AdminCategoryServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAllCategories() async throws -> [REFLEXCore.Category] {
        try await service.fetchAllCategories()
    }

    func createCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        try await service.createCategoryWithId(id, name: name, icon: icon, imageURL: imageURL, sortOrder: sortOrder)
    }

    func updateCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        try await service.updateCategory(id: id, name: name, icon: icon, imageURL: imageURL, sortOrder: sortOrder)
    }

    func deleteCategory(id: String) async throws {
        try await service.deleteCategory(id: id)
    }

    func updateCategorySortOrders(_ categories: [REFLEXCore.Category]) async throws {
        try await service.updateCategorySortOrders(categories)
    }
}

struct LiveAdminCampaignService: AdminCampaignServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAllCampaigns() async throws -> [AdminCampaign] {
        try await service.fetchAllCampaigns()
    }

    func createCampaign(_ input: CampaignInput) async throws -> String {
        try await service.createCampaign(input)
    }

    func updateCampaign(id: String, _ input: CampaignInput) async throws {
        try await service.updateCampaign(id: id, input)
    }

    func deleteCampaign(id: String) async throws {
        try await service.deleteCampaign(id: id)
    }

    func updateCampaignSortOrders(_ campaigns: [AdminCampaign]) async throws {
        try await service.updateCampaignSortOrders(campaigns)
    }

    func fetchHomeSettings() async throws -> HomeSettings {
        try await service.fetchHomeSettings()
    }

    func saveHomeSettings(_ settings: HomeSettings) async throws {
        try await service.saveHomeSettings(settings)
    }
}

struct LiveAdminOrderService: AdminOrderServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAllOrders() async throws -> [AdminOrder] {
        try await service.fetchAllOrders()
    }

    func fetchOrder(id: String) async throws -> AdminOrder? {
        try await service.fetchOrder(id: id)
    }

    func updateOrderStatus(orderId: String, status: OrderStatus) async throws {
        try await service.updateOrderStatus(orderId: orderId, status: status)
    }

    func updateOrderPaymentStatus(orderId: String, paymentStatus: PaymentStatus) async throws -> AdminOrder {
        try await service.updateOrderPaymentStatus(orderId: orderId, paymentStatus: paymentStatus)
    }

    func createRefundRequest(_ input: AdminRefundRequestInput) async throws -> AdminRefundRequest {
        try await service.createRefundRequest(input)
    }
}

struct LiveAdminUserService: AdminUserServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchAllUsers() async throws -> [User] {
        try await service.fetchAllUsers()
    }

    func updateUserRole(userId: String, role: UserRole) async throws {
        try await service.updateUserRole(userId: userId, role: role)
    }

    func setSalesAccess(userId: String, canRecordSales: Bool) async throws {
        try await ManualSaleService().setSalesAccess(userId: userId, canRecordSales: canRecordSales)
    }

    func fetchUserOrderSummary(userId: String, phone: String?) async throws -> UserOrderSummary {
        try await service.fetchUserOrderSummary(userId: userId, phone: phone)
    }
}

struct LiveAdminNotificationService: AdminNotificationServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func sendNotification(_ input: AdminNotificationInput) async throws -> AdminNotificationDispatchResult {
        try await service.sendNotification(input)
    }
}
