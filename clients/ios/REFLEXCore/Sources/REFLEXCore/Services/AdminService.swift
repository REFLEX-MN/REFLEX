import Foundation
import FirebaseFirestore
#if canImport(UIKit)
import UIKit
import Kingfisher
#endif

public struct BackendAdminSessionResponse: Decodable, Sendable {
    public let profile: Profile

    public struct Profile: Decodable, Sendable {
        public let id: String
        public let phone: String?
        public let email: String?
        public let fullName: String?
        public let role: String
        public let createdAt: Date
        /// Copied from the response's top-level `canRecordSales` (admins
        /// always; workers when an admin turned it on). False on old backends.
        public fileprivate(set) var canRecordSales = false

        private enum CodingKeys: String, CodingKey {
            case id, phone, email, fullName, role, createdAt
        }
    }

    private enum CodingKeys: String, CodingKey {
        case profile, canRecordSales
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var profile = try container.decode(Profile.self, forKey: .profile)
        profile.canRecordSales = try container.decodeIfPresent(Bool.self, forKey: .canRecordSales) ?? false
        self.profile = profile
    }
}

public struct MarketSearchResponse: Decodable, Sendable {
    public struct Offer: Decodable, Sendable {
        public let market, link, localized, seller, status, currency: String
        public let image: String
        public let priceMinor, minimum, stock, changeMinor: Int
        public let similarity, salesChange: Int?
    }
    public struct Lead: Codable, Sendable {
        public let title, link: String
        public let image: String?
        public let market: String?
    }
    public struct Source: Decodable, Sendable {
        public let market, status: String
        public let leads: [Lead]
    }
    public let results: [Offer]
    public let publicSearch: [Source]
    public let savedLeads: [Lead]?
    public let truncated, publicEnabled: Bool
}

private struct CaptureBatch: Codable, Sendable {
    struct Item: Codable, Sendable {
        let title, link: String
        let image: String?
    }
    let leads: [Item]
}

private struct MarketFeed: Codable, Sendable {
    struct Offer: Codable, Sendable {
        struct Variant: Codable, Sendable {
            let skuId, label: String
            let priceMinor, stock: Int
        }
        let link, title, seller, currency: String
        let description, category: String?
        let minimum, observedAt: Int
        let sold: Int?
        let rating: Double?
        let images: [String]
        let variants: [Variant]
    }
    let offers: [Offer]
}

/// Admin service for product, category, and campaign management
@Observable
public final class AdminService {
    public static let shared = AdminService()

    private let apiClient: APIClientProtocol

    public var isLoading = false
    public var error: Error?

    public init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    // MARK: - Product Management

    public func searchMarkets(query: String, market: String?, sort: String, image: String?, live: Bool) async throws -> MarketSearchResponse {
        struct Search: Encodable, Sendable {
            let q: String
            let markets: [String]?
            let sort: String
            let image: String?
            let live: Bool
        }
        return try await apiClient.request(
            "/v1/admin/markets/search", method: .post,
            body: Search(q: query, markets: market.map { [$0] }, sort: sort, image: image, live: live),
            requiresAuth: true, requiresAppCheck: true, idempotencyKey: nil, queryItems: nil
        )
    }

    public func saveMarketLeads(_ leads: [MarketSearchResponse.Lead]) async throws -> (updated: Int, skipped: Int) {
        let batch = CaptureBatch(leads: leads.map { .init(title: $0.title, link: $0.link, image: $0.image) })
        return try await uploadBatch(batch, path: "leads")
    }

    public func uploadMarketFeed(_ data: Data) async throws -> (updated: Int, skipped: Int) {
        let decoder = JSONDecoder()
        if let batch = try? decoder.decode(CaptureBatch.self, from: data) {
            return try await uploadBatch(batch, path: "leads")
        }
        return try await uploadBatch(decoder.decode(MarketFeed.self, from: data), path: "feed")
    }

    private func uploadBatch(_ body: any Encodable & Sendable, path: String) async throws -> (updated: Int, skipped: Int) {
        struct Result: Decodable, Sendable { let updated, skipped: Int }
        let result: Result = try await apiClient.request(
            "/v1/admin/markets/\(path)", method: .post, body: body, requiresAuth: true,
            requiresAppCheck: true, idempotencyKey: UUID().uuidString, queryItems: nil
        )
        return (result.updated, result.skipped)
    }

    public func importSupplierProduct(
        link: String, cargoMnt: Int, markupMnt: Int, etaMinDays: Int, etaMaxDays: Int
    ) async throws -> AdminProduct {
        struct ImportRequest: Encodable, Sendable {
            let link: String
            let cargoMnt: Int
            let markupMnt: Int
            let preorder: ProductPreorder
        }

        let product: BackendProductDTO = try await apiClient.request(
            "/v1/admin/markets/import", method: .post,
            body: ImportRequest(
                link: link, cargoMnt: cargoMnt, markupMnt: markupMnt,
                preorder: ProductPreorder(etaMinDays: etaMinDays, etaMaxDays: etaMaxDays)
            ),
            requiresAuth: true, requiresAppCheck: true,
            idempotencyKey: UUID().uuidString, queryItems: nil
        )
        return AdminProduct(dto: product)
    }

    /// Create a new product
    public func createProduct(_ input: ProductInput) async throws -> String {
        isLoading = true
        defer { isLoading = false }

        try Self.validateVideosForUpload(input.videos)
        let productId = UUID().uuidString
        let uploadedImageAssets = try await uploadImages(input.images, preferredPath: "products/\(productId).jpg")
        let uploadedVideoAssets = try await uploadVideos(input.videos, preferredPath: "products/\(productId).mp4")
        let uploadedAssets = uploadedImageAssets + uploadedVideoAssets
        let media = productMediaMutations(
            input: input,
            uploadedImageAssets: uploadedImageAssets,
            uploadedVideoAssets: uploadedVideoAssets
        )

        do {
            let saved = try await saveProduct(id: nil, input, media: media)
            return saved.id
        } catch {
            await cleanupUploadedAssets(uploadedAssets)
            throw error
        }
    }

    /// Update an existing product. Storage cleanup only touches media in
    /// `input.openedMediaURLs` that the admin removed. Throws `AdminError.productDeleted` when the product is
    /// gone (never recreates it).
    public func updateProduct(id: String, _ input: ProductInput) async throws {
        isLoading = true
        defer { isLoading = false }

        try Self.validateVideosForUpload(input.videos)
        guard let currentProduct = try await fetchProductDTO(id: id) else {
            throw AdminError.productDeleted
        }
        var preparedInput = input
        if preparedInput.sortOrder == nil {
            preparedInput.sortOrder = currentProduct.sortOrder
        }
        let uploadedImageAssets = try await uploadImages(input.images, preferredPath: "products/\(id).jpg")
        let uploadedVideoAssets = try await uploadVideos(input.videos, preferredPath: "products/\(id).mp4")
        let uploadedAssets = uploadedImageAssets + uploadedVideoAssets
        let media = productMediaMutations(
            input: preparedInput,
            uploadedImageAssets: uploadedImageAssets,
            uploadedVideoAssets: uploadedVideoAssets
        )

        do {
            _ = try await saveProduct(id: id, preparedInput, media: media)
        } catch {
            await cleanupUploadedAssets(uploadedAssets)
            if case BackendAPIError.server(statusCode: 404, _) = error {
                throw AdminError.productDeleted
            }
            throw error
        }

        // Only media the form saw at open and the admin removed. Photos
        // another admin added meanwhile are never in that list.
        let retainedURLs = Set(media.map(\.url))
        let removedURLs = Set(input.openedMediaURLs ?? []).subtracting(retainedURLs)
        await cleanupImageURLs(Array(removedURLs))
    }

    /// Backend upload limits. Checked before any upload starts so a bad
    /// video never leaves orphaned images behind.
    public static let maxVideoUploadBytes = 30 * 1024 * 1024
    public static let allowedVideoContentTypes: Set<String> = ["video/mp4", "video/quicktime"]

    static func validateVideosForUpload(_ videos: [ProductVideoInput]) throws {
        if videos.contains(where: { $0.data.count > maxVideoUploadBytes }) {
            throw AdminError.videoTooLarge
        }
        if videos.contains(where: { !allowedVideoContentTypes.contains($0.contentType) }) {
            throw AdminError.videoTypeNotSupported
        }
    }

    /// Delete a product and let the backend clean up any linked media.
    public func deleteProduct(id: String) async throws {
        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/products/\(id)",
            method: .delete,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    /// Legacy API retained for compatibility.
    public func permanentlyDeleteProduct(id: String) async throws {
        try await deleteProduct(id: id)
    }

    /// Update stock for a specific size.
    public func updateStock(productId: String, size: ProductSize, count: Int) async throws {
        guard var currentProduct = try await fetchProductDTO(id: productId) else {
            throw AdminError.productNotFound
        }
        let expectedStock = currentProduct.stock
        currentProduct.stock[size.rawValue] = max(0, count)
        try await updateProductRecord(productId: productId, from: currentProduct, expectedStock: expectedStock)
    }

    /// Decrease stock after purchase.
    public func decreaseStock(productId: String, size: ProductSize, quantity: Int) async throws {
        guard var currentProduct = try await fetchProductDTO(id: productId) else {
            throw AdminError.productNotFound
        }
        let expectedStock = currentProduct.stock
        let currentCount = currentProduct.stock[size.rawValue, default: 0]
        currentProduct.stock[size.rawValue] = max(0, currentCount - quantity)
        try await updateProductRecord(productId: productId, from: currentProduct, expectedStock: expectedStock)

        let newCount = currentProduct.stock[size.rawValue, default: 0]
        if newCount <= 3 && newCount > 0 {
            AlertService.shared.send(type: .appError, details: [
                "alert": "Low stock warning",
                "product_id": productId,
                "size": size.rawValue,
                "remaining": "\(newCount)"
            ])
        } else if newCount == 0 {
            AlertService.shared.send(type: .appError, details: [
                "alert": "Out of stock",
                "product_id": productId,
                "size": size.rawValue
            ])
        }
    }

    // MARK: - Image Management

    /// Upload image via signed URL.
    public func uploadImage(_ imageData: Data, path: String) async throws -> String {
        let folder = AdminUploadFolder(path: path)
        let fileName = path.split(separator: "/").last.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
            ?? "\(UUID().uuidString).jpg"

        let signedUpload: BackendSignedUploadResponse = try await apiClient.request(
            "/v1/admin/media/upload-url",
            method: .post,
            body: BackendSignedUploadRequest(
                contentType: "image/jpeg",
                fileName: fileName,
                folder: folder.rawValue
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )

        try await upload(data: imageData, to: signedUpload.uploadURL, contentType: "image/jpeg")
        return signedUpload.publicURL
    }

    /// Delete image via backend admin API.
    public func deleteImage(url: String) async throws {
        try await deleteMedia(objectPath: nil, url: url)
    }

    /// Compress image for upload
#if canImport(UIKit)
    public static func compressImage(
        _ image: UIImage,
        maxSizeKB: Int = 500,
        maxDimension: CGFloat = 1600
    ) -> Data? {
        let normalizedImage = resizedImageIfNeeded(image, maxDimension: maxDimension)
        var compression: CGFloat = 1.0
        let maxBytes = maxSizeKB * 1024

        guard var imageData = normalizedImage.jpegData(compressionQuality: compression) else {
            return nil
        }

        while imageData.count > maxBytes && compression > 0.1 {
            compression -= 0.1
            if let newData = normalizedImage.jpegData(compressionQuality: compression) {
                imageData = newData
            }
        }

        return imageData
    }

    private static func resizedImageIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longestEdge = max(image.size.width, image.size.height)
        guard longestEdge > maxDimension, longestEdge > 0 else {
            return image
        }

        let scale = maxDimension / longestEdge
        let targetSize = CGSize(
            width: floor(image.size.width * scale),
            height: floor(image.size.height * scale)
        )
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
#endif

    // MARK: - Category Management

    /// Create a new category
    public func createCategory(name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws -> String {
        let response: BackendCategoryDTO = try await apiClient.request(
            "/v1/admin/categories",
            method: .post,
            body: BackendCategoryMutation(
                name: name,
                icon: icon,
                imageURL: imageURL,
                sortOrder: sortOrder
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return response.id
    }

    /// Update a category
    public func updateCategory(id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        let _: BackendCategoryDTO = try await apiClient.request(
            "/v1/admin/categories/\(id)",
            method: .put,
            body: BackendCategoryMutation(
                name: name,
                icon: icon,
                imageURL: imageURL,
                sortOrder: sortOrder
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    /// Delete a category
    public func deleteCategory(id: String) async throws {
        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/categories/\(id)",
            method: .delete,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    // MARK: - Fetch Products (Admin view - includes archived)

    public func fetchAllProducts() async throws -> [AdminProduct] {
        let products = try await fetchProductDTOs(limit: nil)
        return products.map(AdminProduct.init(dto:))
    }

    // MARK: - Category Management (Full CRUD)

    /// Fetch all categories
    public func fetchAllCategories() async throws -> [Category] {
        let categories = try await fetchCategoryDTOs(limit: nil)
        return categories.map { dto in
            Category(
                id: dto.id,
                name: dto.name,
                icon: dto.icon,
                imageURL: dto.imageURL,
                sortOrder: dto.sortOrder
            )
        }
    }

    /// Create a new category with a custom ID. The backend answers 409 when
    /// the ID is taken, surfaced as `AdminError.categoryAlreadyExists`.
    public func createCategoryWithId(_ id: String, name: String, icon: String?, imageURL: String?, sortOrder: Int) async throws {
        do {
            let _: BackendCategoryDTO = try await apiClient.request(
                "/v1/admin/categories/\(id)",
                method: .put,
                body: BackendCategoryMutation(
                    name: name,
                    icon: icon,
                    imageURL: imageURL,
                    sortOrder: sortOrder,
                    createOnly: true
                ),
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: UUID().uuidString,
                queryItems: nil
            )
        } catch BackendAPIError.server(statusCode: 409, _) {
            throw AdminError.categoryAlreadyExists
        }
    }

    /// Update category sort orders (for reordering)
    public func updateCategorySortOrders(_ categories: [Category]) async throws {
        for (index, category) in categories.enumerated() {
            try await updateCategory(
                id: category.id,
                name: category.name,
                icon: category.icon,
                imageURL: category.imageURL,
                sortOrder: index
            )
        }
    }

    // MARK: - Campaign Management

    /// Fetch all campaigns
    public func fetchAllCampaigns() async throws -> [AdminCampaign] {
        let campaigns = try await fetchCampaignDTOs(limit: nil)
        return campaigns.map(AdminCampaign.init(dto:))
    }

    /// Create a new campaign
    public func createCampaign(_ input: CampaignInput) async throws -> String {
        isLoading = true
        defer { isLoading = false }

        let uploadedAsset = try await uploadSingleImage(input.imageData, preferredPath: "campaigns/\(UUID().uuidString).jpg")

        do {
            let saved = try await saveCampaign(id: nil, input, imageURL: uploadedAsset?.publicURL ?? input.existingImageURL)
            return saved.id
        } catch {
            if let uploadedAsset {
                await cleanupUploadedAssets([uploadedAsset])
            }
            throw error
        }
    }

    /// Update an existing campaign
    public func updateCampaign(id: String, _ input: CampaignInput) async throws {
        isLoading = true
        defer { isLoading = false }

        let currentCampaign = try await fetchCampaignDTO(id: id)
        let uploadedAsset = try await uploadSingleImage(input.imageData, preferredPath: "campaigns/\(id).jpg")
        let finalImageURL = uploadedAsset?.publicURL ?? input.existingImageURL

        do {
            _ = try await saveCampaign(id: id, input, imageURL: finalImageURL)
            let removedImageURL: String?
            if let currentImageURL = currentCampaign?.imageURL, currentImageURL != finalImageURL {
                removedImageURL = currentImageURL
            } else {
                removedImageURL = nil
            }
            if let removedImageURL {
                await cleanupImageURLs([removedImageURL])
            }
        } catch {
            if let uploadedAsset {
                await cleanupUploadedAssets([uploadedAsset])
            }
            throw error
        }
    }

    /// Delete a campaign
    public func deleteCampaign(id: String) async throws {
        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/campaigns/\(id)",
            method: .delete,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    /// Update campaign sort orders
    public func updateCampaignSortOrders(_ campaigns: [AdminCampaign]) async throws {
        for (index, campaign) in campaigns.enumerated() {
            var input = CampaignInput()
            input.title = campaign.title
            input.subtitle = campaign.subtitle
            input.imageData = nil
            input.existingImageURL = campaign.imageURL
            input.videoURL = campaign.videoURL
            input.ctaText = campaign.ctaText
            input.linkType = campaign.linkType
            input.linkId = campaign.linkId
            input.externalURL = campaign.externalURL
            input.isActive = campaign.isActive
            input.sortOrder = index
            _ = try await saveCampaign(id: campaign.id, input, imageURL: campaign.imageURL)
        }
    }

    // MARK: - Home Settings

    public func fetchHomeSettings() async throws -> HomeSettings {
        let dto: BackendHomeSettingsDTO = try await apiClient.request(
            "/v1/admin/home-settings",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )

        return HomeSettings(
            featuredHeader: dto.featuredHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Трэнд" : dto.featuredHeader,
            featuredProductIds: dto.featuredProductIds,
            featuredLinkMode: dto.featuredLinkMode.toFeaturedLinkMode(),
            featuredHeroCampaignId: dto.featuredHeroCampaignId,
            featuredCustomCategoryId: dto.featuredCustomCategoryId ?? Category.allId,
            showFeaturedSection: dto.showFeaturedSection ?? true,
            showNewArrivalsSection: dto.showNewArrivalsSection ?? true,
            showSaleSection: dto.showSaleSection ?? true,
            showRecentlyViewedSection: dto.showRecentlyViewedSection ?? true,
            homeSections: dto.homeSections ?? []
        )
    }

    public func saveHomeSettings(_ settings: HomeSettings) async throws {
        let _: BackendHomeSettingsDTO = try await apiClient.request(
            "/v1/admin/home-settings",
            method: .put,
            body: BackendHomeSettingsMutation(
                featuredHeader: settings.featuredHeader,
                featuredProductIds: Array(settings.featuredProductIds.prefix(20)),
                featuredLinkMode: settings.featuredLinkMode.toBackendValue(
                    featuredProductIds: settings.featuredProductIds,
                    featuredCustomCategoryId: settings.featuredCustomCategoryId
                ),
                featuredHeroCampaignId: settings.featuredHeroCampaignId,
                featuredCustomCategoryId: settings.featuredCustomCategoryId,
                showFeaturedSection: settings.showFeaturedSection,
                showNewArrivalsSection: settings.showNewArrivalsSection,
                showSaleSection: settings.showSaleSection,
                showRecentlyViewedSection: settings.showRecentlyViewedSection,
                homeSections: settings.homeSections
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    // MARK: - Order Management (Admin)

    /// Fetch recent orders (for admin)
    public func fetchAllOrders() async throws -> [AdminOrder] {
        let orders = try await fetchOrderDTOs(limit: nil)
        return orders.map(AdminOrder.init(dto:))
    }

    /// Fetch a single order by id (for admin)
    public func fetchOrder(id: String) async throws -> AdminOrder? {
        guard let dto = try await fetchOrderDTO(id: id) else {
            return nil
        }
        return AdminOrder(dto: dto)
    }

    /// Update order status
    public func updateOrderStatus(orderId: String, status: OrderStatus) async throws {
        let _: BackendOrderDTO = try await apiClient.request(
            "/v1/admin/orders/\(orderId)/status",
            method: .patch,
            body: BackendOrderStatusMutation(
                status: status.rawValue,
                paymentStatus: nil
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    /// Requests cancellation for refund settlement. The server preserves
    /// dispatched fulfillment and partial payments; callers use its response.
    @discardableResult
    public func updateOrderPaymentStatus(orderId: String, paymentStatus: PaymentStatus) async throws -> AdminOrder {
        guard let order = try await fetchOrderDTO(id: orderId) else {
            throw AdminError.productNotFound
        }
        let updated: BackendOrderDTO = try await apiClient.request(
            "/v1/admin/orders/\(orderId)/status",
            method: .patch,
            body: BackendOrderStatusMutation(
                status: paymentStatus == .refunded
                    ? OrderStatus.cancelled.rawValue
                    : order.status.toOrderStatus().rawValue,
                paymentStatus: paymentStatus.rawValue
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminOrder(dto: updated)
    }

    // MARK: - User Management (Admin)

    /// Fetch recent users (for admin)
    public func fetchAllUsers() async throws -> [User] {
        let users = try await fetchUserDTOs(limit: nil)
        return users.map { dto in
            User(
                id: dto.id,
                phone: dto.phone,
                email: dto.email,
                fullName: dto.fullName,
                role: dto.role.toUserRole(),
                createdAt: dto.createdAt,
                canRecordSales: dto.canRecordSales ?? false
            )
        }
    }

    /// Update user role
    public func updateUserRole(userId: String, role: UserRole) async throws {
        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/users/\(userId)/role",
            method: .patch,
            body: BackendUserRoleMutation(role: role.rawValue),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    // MARK: - Admin Allowlist

    public func fetchAdminAllowlist() async throws -> [AdminAllowlistEntry] {
        let entries: [BackendAllowlistEntryDTO] = try await apiClient.request(
            "/v1/admin/allowlist",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        return entries.compactMap { dto in
            guard let role = AllowlistRole(rawValue: dto.role) else { return nil }
            return AdminAllowlistEntry(
                phone: dto.phone,
                role: role,
                addedByUid: dto.addedByUid,
                addedByPhone: dto.addedByPhone,
                addedAt: dto.addedAt,
                updatedAt: dto.updatedAt
            )
        }
    }

    public func upsertAdminAllowlistEntry(phone: String, role: AllowlistRole) async throws -> AdminAllowlistEntry {
        let dto: BackendAllowlistEntryDTO = try await apiClient.request(
            "/v1/admin/allowlist",
            method: .post,
            body: BackendAllowlistMutation(phone: phone, role: role.rawValue),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        guard let mappedRole = AllowlistRole(rawValue: dto.role) else {
            throw BackendAPIError.invalidResponse
        }
        return AdminAllowlistEntry(
            phone: dto.phone,
            role: mappedRole,
            addedByUid: dto.addedByUid,
            addedByPhone: dto.addedByPhone,
            addedAt: dto.addedAt,
            updatedAt: dto.updatedAt
        )
    }

    public func revokeAdminAllowlistEntry(phone: String) async throws {
        let encodedPhone = phone.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? phone
        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/allowlist/\(encodedPhone)",
            method: .delete,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    public func fetchDashboardOverview() async throws -> AdminDashboardOverview {
        let dashboard: BackendAdminDashboardDTO = try await apiClient.request(
            "/v1/admin/dashboard",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        return AdminDashboardOverview(dto: dashboard)
    }

    public func applySeedManifest(json: String) async throws -> AdminSeedJobResult {
        let manifest = try BackendSeedManifestDocument(json: json)
        let result: BackendSeedJobResultDTO = try await apiClient.request(
            "/v1/admin/maintenance/seed",
            method: .post,
            body: manifest,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminSeedJobResult(dto: result)
    }

    // MARK: - Notifications (Admin)

    public func sendNotification(_ input: AdminNotificationInput) async throws -> AdminNotificationDispatchResult {
        let response: AdminNotificationDispatchResult = try await apiClient.request(
            "/v1/admin/notifications/send",
            method: .post,
            body: BackendAdminNotificationRequest(
                userId: input.userId,
                audience: input.sendToAll ? "all" : "single",
                type: input.type.backendNotificationTypeValue,
                title: input.title,
                body: input.body,
                payload: input.payload
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return response
    }

    public func reindexSearch() async throws -> AdminSearchReindexResult {
        let response: BackendSearchReindexResponse = try await apiClient.request(
            "/v1/admin/maintenance/reindex-search",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminSearchReindexResult(indexed: response.indexed)
    }

    public func fetchDuplicateProductReport() async throws -> DuplicateProductReport {
        let response: BackendDuplicateProductReportDTO = try await apiClient.request(
            "/v1/admin/maintenance/find-duplicate-products",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return DuplicateProductReport(dto: response)
    }

    public func deleteDuplicateProducts(
        productIDs: [String],
        deleteStorageObjects: Bool = false
    ) async throws -> DeleteDuplicateProductsResult {
        let response: BackendDeleteDuplicateProductsResponse = try await apiClient.request(
            "/v1/admin/maintenance/delete-duplicate-products",
            method: .post,
            body: BackendDeleteDuplicateProductsRequest(
                productIds: productIDs,
                deleteStorageObjects: deleteStorageObjects
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return DeleteDuplicateProductsResult(
            deleted: response.deleted,
            storageObjectsDeleted: response.storageObjectsDeleted
        )
    }

    public func syncDeliveryMetadata() async throws -> AdminDeliveryMetadataSyncResult {
        let response: BackendDeliveryMetadataSyncResponse = try await apiClient.request(
            "/v1/admin/maintenance/sync-delivery-metadata",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminDeliveryMetadataSyncResult(
            districtsSynced: response.duuregCount,
            khoroosSynced: response.horooCount
        )
    }

    public func reconcilePayments() async throws -> AdminPaymentReconciliationResult {
        let response: BackendPaymentReconciliationResponse = try await apiClient.request(
            "/v1/admin/maintenance/reconcile-payments",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminPaymentReconciliationResult(
            checked: response.checked,
            finalized: response.finalized
        )
    }

    // MARK: - Dashboard Stats

    /// Fetch dashboard statistics
    public func fetchDashboardStats() async throws -> DashboardStats {
        async let ordersTask = fetchOrderDTOs(limit: nil)
        async let productsTask = fetchProductDTOs(limit: nil)
        async let usersTask = fetchUserDTOs(limit: nil)

        let (orders, products, users) = try await (ordersTask, productsTask, usersTask)

        var totalRevenue = 0.0
        var pendingCount = 0
        var todayOrderCount = 0
        var todayRevenue = 0.0
        var monthRevenue = 0.0
        var orderStatusCounts: [String: Int] = [
            OrderStatus.pending.rawValue: 0,
            OrderStatus.confirmed.rawValue: 0,
            OrderStatus.processing.rawValue: 0,
            OrderStatus.shipped.rawValue: 0,
            OrderStatus.delivered.rawValue: 0,
            OrderStatus.cancelled.rawValue: 0
        ]

        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now

        for order in orders {
            let status = order.status.toOrderStatus()
            let paymentStatus = order.paymentStatus.toPaymentStatus()
            orderStatusCounts[status.rawValue, default: 0] += 1

            if status == .pending {
                pendingCount += 1
            }

            if paymentStatus == .paid {
                let total = Double(order.total)
                totalRevenue += total

                if order.createdAt >= startOfToday {
                    todayOrderCount += 1
                    todayRevenue += total
                }

                if order.createdAt >= startOfMonth {
                    monthRevenue += total
                }
            }
        }

        let productCount = products.filter { $0.status.lowercased() == "active" }.count
        let userCount = users.count

        return DashboardStats(
            totalRevenue: totalRevenue,
            monthRevenue: monthRevenue,
            todayRevenue: todayRevenue,
            totalOrders: orders.count,
            todayOrders: todayOrderCount,
            pendingOrders: pendingCount,
            productCount: productCount,
            userCount: userCount,
            orderStatusCounts: orderStatusCounts
        )
    }

    /// Fetch revenue data for chart (last 7 days)
    public func fetchRevenueChartData() async throws -> [ChartDataPoint] {
        let orders = try await fetchOrderDTOs(limit: nil)
        let calendar = Calendar.current
        let now = Date()
        var dailyRevenue: [Date: Double] = [:]

        for index in 0..<7 {
            let date = calendar.date(byAdding: .day, value: -6 + index, to: calendar.startOfDay(for: now)) ?? now
            dailyRevenue[date] = 0
        }

        for order in orders where order.paymentStatus.lowercased() == PaymentStatus.paid.rawValue {
            let dayStart = calendar.startOfDay(for: order.createdAt)
            if dailyRevenue[dayStart] != nil {
                dailyRevenue[dayStart, default: 0] += Double(order.total)
            }
        }

        return dailyRevenue.sorted { $0.key < $1.key }.map { date, revenue in
            ChartDataPoint(date: date, value: revenue)
        }
    }

    /// Fetch daily order counts for chart (last 7 days)
    public func fetchDailyOrderCounts() async throws -> [DailyOrderData] {
        let orders = try await fetchOrderDTOs(limit: nil)
        let calendar = Calendar.current
        let now = Date()
        var dailyOrders: [Date: Int] = [:]

        for index in 0..<7 {
            let date = calendar.date(byAdding: .day, value: -6 + index, to: calendar.startOfDay(for: now)) ?? now
            dailyOrders[date] = 0
        }

        for order in orders {
            let dayStart = calendar.startOfDay(for: order.createdAt)
            if dailyOrders[dayStart] != nil {
                dailyOrders[dayStart, default: 0] += 1
            }
        }

        return dailyOrders.sorted { $0.key < $1.key }.map { date, count in
            DailyOrderData(date: date, count: count)
        }
    }

    /// Fetch top selling products
    public func fetchTopProducts(limit: Int = 5) async throws -> [TopProduct] {
        let orders = try await fetchOrderDTOs(limit: nil)
        var productSales: [String: (name: String, quantity: Int, revenue: Double)] = [:]
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast

        for order in orders where
            order.paymentStatus.lowercased() == PaymentStatus.paid.rawValue &&
            order.createdAt >= cutoffDate
        {
            for item in order.items {
                let existing = productSales[item.productId] ?? (name: item.productName, quantity: 0, revenue: 0)
                productSales[item.productId] = (
                    name: item.productName,
                    quantity: existing.quantity + item.quantity,
                    revenue: existing.revenue + Double(item.unitPrice * item.quantity)
                )
            }
        }

        return Array(productSales.sorted { $0.value.quantity > $1.value.quantity }.prefix(limit)).map { productId, info in
            TopProduct(id: productId, name: info.name, quantitySold: info.quantity, revenue: info.revenue)
        }
    }

    public func fetchUserOrderSummary(userId: String, phone: String?) async throws -> UserOrderSummary {
        let orders = try await fetchAllOrders()
        let normalizedUserPhone = normalizedPhoneDigits(phone)
        let matchingOrders = orders.filter { order in
            if order.userId == userId {
                return true
            }
            guard let normalizedUserPhone, !normalizedUserPhone.isEmpty else {
                return false
            }
            return normalizedPhoneDigits(order.phone) == normalizedUserPhone
        }

        let totalSpent = matchingOrders
            .filter { $0.paymentStatus == .paid }
            .reduce(0.0) { $0 + $1.total }

        return UserOrderSummary(
            orderCount: matchingOrders.count,
            totalSpent: totalSpent,
            latestOrderAt: matchingOrders.compactMap(\.createdAt).max()
        )
    }

    // MARK: - Reviews & Feedback

    public func fetchReviews(status: String? = nil, limit: Int = 50) async throws -> [AdminReviewRecord] {
        let reviews = try await fetchReviewDTOs(status: status, limit: limit)
        return reviews.map(AdminReviewRecord.init(dto:))
    }

    public func moderateReview(reviewId: String, status: String) async throws -> AdminReviewRecord {
        let review: BackendReviewDTO = try await apiClient.request(
            "/v1/admin/reviews/\(reviewId)",
            method: .patch,
            body: BackendReviewModerationMutation(status: status),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminReviewRecord(dto: review)
    }

    public func fetchFeedback(type: String? = nil, userId: String? = nil, limit: Int = 50) async throws -> AdminFeedbackListResponse {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let type, !type.isEmpty {
            queryItems.append(URLQueryItem(name: "type", value: type))
        }
        if let userId, !userId.isEmpty {
            queryItems.append(URLQueryItem(name: "userId", value: userId))
        }
        let response: BackendFeedbackListResponse = try await apiClient.request(
            "/v1/admin/feedback",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: queryItems
        )
        return AdminFeedbackListResponse(
            items: response.items.map(AdminFeedbackRecord.init(dto:)),
            summary: AdminFeedbackSummary(dto: response.summary)
        )
    }

    public func fetchAuditLogs(actorUid: String? = nil, targetType: String? = nil, limit: Int = 100) async throws -> [AdminAuditLogRecord] {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let actorUid, !actorUid.isEmpty {
            queryItems.append(URLQueryItem(name: "actorUid", value: actorUid))
        }
        if let targetType, !targetType.isEmpty {
            queryItems.append(URLQueryItem(name: "targetType", value: targetType))
        }
        let response: [BackendAuditLogDTO] = try await apiClient.request(
            "/v1/admin/audit-logs",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: queryItems
        )
        return response.map(AdminAuditLogRecord.init(dto:))
    }

    public func fetchMobileAppConfig() async throws -> AdminMobileAppConfig {
        let response: BackendMobileAppConfigDTO = try await apiClient.request(
            "/v1/admin/app-config/mobile",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        return AdminMobileAppConfig(dto: response)
    }

    public func updateMobileAppConfig(_ config: AdminMobileAppConfigInput) async throws -> AdminMobileAppConfig {
        let response: BackendMobileAppConfigDTO = try await apiClient.request(
            "/v1/admin/app-config/mobile",
            method: .put,
            body: BackendMobileAppConfigMutation(
                minimumAppVersion: config.minimumAppVersion,
                latestAppVersion: config.latestAppVersion,
                forceUpdate: config.forceUpdate,
                algoliaAppId: config.algoliaAppId,
                algoliaSearchApiKey: config.algoliaSearchApiKey
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminMobileAppConfig(dto: response)
    }

    public func sendNotification(_ input: AdminNotificationSendInput) async throws -> AdminNotificationSendResult {
        let response: BackendAdminNotificationResponse = try await apiClient.request(
            "/v1/admin/notifications/send",
            method: .post,
            body: BackendAdminNotificationRequest(
                userId: input.userId,
                audience: "single",
                type: input.type.rawValue,
                title: input.title,
                body: input.body,
                payload: input.payload
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminNotificationSendResult(dto: response)
    }

    public func createRefundRequest(_ input: AdminRefundRequestInput) async throws -> AdminRefundRequest {
        let response: BackendRefundRequestDTO = try await apiClient.request(
            "/v1/admin/orders/\(input.orderId)/refund-request",
            method: .post,
            body: BackendRefundRequestMutation(
                reason: input.reason,
                notes: input.notes,
                amount: input.amount,
                externalReference: input.externalReference
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return AdminRefundRequest(dto: response)
    }

    // MARK: - Private helpers

    private func productMediaMutations(
        input: ProductInput,
        uploadedImageAssets: [UploadedAsset],
        uploadedVideoAssets: [UploadedAsset]
    ) -> [BackendProductImageMutation] {
        var media: [BackendProductImageMutation] = []
        let colorByKey = input.colors.reduce(into: [String: String]()) { result, color in
            let key = Self.normalizedProductColorKey(color)
            guard !key.isEmpty, result[key] == nil else { return }
            result[key] = color
        }
        for url in input.existingImageURLs {
            media.append(BackendProductImageMutation(
                url: url,
                color: Self.normalizedProductImageColor(input.existingImageColors[url], colorByKey: colorByKey),
                isVideo: false,
                sortOrder: media.count
            ))
        }
        for url in input.existingProductVideoURLs {
            media.append(BackendProductImageMutation(url: url, color: nil, isVideo: true, sortOrder: media.count))
        }
        for (index, asset) in uploadedImageAssets.enumerated() {
            media.append(BackendProductImageMutation(
                url: asset.publicURL,
                color: Self.normalizedProductImageColor(input.newImageColors[index], colorByKey: colorByKey),
                isVideo: false,
                sortOrder: media.count
            ))
        }
        for asset in uploadedVideoAssets {
            media.append(BackendProductImageMutation(url: asset.publicURL, color: nil, isVideo: true, sortOrder: media.count))
        }
        return media.enumerated().map { index, item in
            BackendProductImageMutation(url: item.url, color: item.color, isVideo: item.isVideo, sortOrder: index)
        }
    }

    private static func normalizedProductImageColor(_ color: String?, colorByKey: [String: String]) -> String? {
        guard let color else { return nil }
        return colorByKey[normalizedProductColorKey(color)]
    }

    private static func normalizedProductColorKey(_ color: String) -> String {
        color.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func saveProduct(id: String?, _ input: ProductInput, media: [BackendProductImageMutation]) async throws -> BackendProductDTO {
        let sortOrder = try await resolveProductSortOrder(id: id, requestedSortOrder: input.sortOrder)
        let mutation = BackendProductMutation(
            name: input.name,
            description: input.description,
            price: currencyAmount(from: input.price),
            salePrice: input.salePrice.map { self.currencyAmount(from: $0) },
            images: media,
            videoURL: input.videoURL,
            colors: input.colors,
            sizes: input.sizes.map(\.rawValue),
            stock: input.stock,
            expectedStock: id == nil ? nil : input.expectedStock,
            categoryId: input.categoryId,
            featured: input.isFeatured,
            isNewArrival: input.isNewArrival,
            status: input.isActive ? "active" : "archived",
            externalURL: input.externalUrl,
            sortOrder: sortOrder,
            preorder: input.preorder
        )

        return try await apiClient.request(
            id.map { "/v1/admin/products/\($0)" } ?? "/v1/admin/products",
            method: id == nil ? .post : .put,
            body: mutation,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    private func updateProductRecord(productId: String, from dto: BackendProductDTO, expectedStock: [String: Int]) async throws {
        let _: BackendProductDTO = try await apiClient.request(
            "/v1/admin/products/\(productId)",
            method: .put,
            body: BackendProductMutation(
                name: dto.name,
                description: dto.description,
                price: dto.price,
                salePrice: dto.salePrice,
                images: dto.images.enumerated().map { index, image in
                    BackendProductImageMutation(url: image.url, color: image.color, isVideo: image.isVideo, sortOrder: image.sortOrder == 0 ? index : image.sortOrder)
                },
                videoURL: dto.videoURL,
                colors: dto.colors,
                sizes: dto.sizes,
                stock: dto.stock,
                expectedStock: expectedStock,
                categoryId: dto.categoryId,
                featured: dto.featured,
                isNewArrival: dto.isNewArrival,
                status: dto.status,
                externalURL: dto.externalURL,
                sortOrder: dto.sortOrder,
                preorder: dto.preorder
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    private func saveCampaign(id: String?, _ input: CampaignInput, imageURL: String?) async throws -> BackendCampaignDTO {
        guard let imageURL, !imageURL.isEmpty else {
            throw AdminError.imageUploadFailed
        }

        let mutation = BackendCampaignMutation(
            title: input.title,
            subtitle: input.subtitle,
            imageURL: imageURL,
            videoURL: input.videoURL,
            ctaText: input.ctaText,
            linkType: input.linkType.toBackendValue(),
            linkId: input.linkType == .external ? (input.externalURL ?? input.linkId) : input.linkId,
            externalURL: input.externalURL,
            isActive: input.isActive,
            sortOrder: input.sortOrder
        )

        return try await apiClient.request(
            id.map { "/v1/admin/campaigns/\($0)" } ?? "/v1/admin/campaigns",
            method: id == nil ? .post : .put,
            body: mutation,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    private func fetchProductDTO(id: String) async throws -> BackendProductDTO? {
        let products = try await fetchProductDTOs(limit: nil)
        return products.first { $0.id == id }
    }

    private func fetchCampaignDTO(id: String) async throws -> BackendCampaignDTO? {
        let campaigns = try await fetchCampaignDTOs(limit: nil)
        return campaigns.first { $0.id == id }
    }

    private func fetchOrderDTO(id: String) async throws -> BackendOrderDTO? {
        do {
            let order: BackendOrderDTO = try await apiClient.request(
                "/v1/admin/orders/\(id)",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            return order
        } catch BackendAPIError.server(404, let response) where response.code == "order_not_found" {
            return nil
        } catch BackendAPIError.server(404, let response) where response.code == "not_found" {
            // Older backends lack the single-order route. Keep their rows visible during rollout.
            return try await fetchOrderDTOs(limit: nil).first { $0.id == id }
        }
    }

    private func fetchProductDTOs(limit: Int?) async throws -> [BackendProductDTO] {
        try await apiClient.request(
            "/v1/admin/products",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: listQueryItems(limit: limit)
        )
    }

    private func fetchCategoryDTOs(limit: Int?) async throws -> [BackendCategoryDTO] {
        try await apiClient.request(
            "/v1/admin/categories",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: listQueryItems(limit: limit)
        )
    }

    private func fetchCampaignDTOs(limit: Int?) async throws -> [BackendCampaignDTO] {
        try await apiClient.request(
            "/v1/admin/campaigns",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: listQueryItems(limit: limit)
        )
    }

    private func fetchOrderDTOs(limit: Int?) async throws -> [BackendOrderDTO] {
        try await apiClient.request(
            "/v1/admin/orders",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: listQueryItems(limit: limit)
        )
    }

    private func fetchUserDTOs(limit: Int?) async throws -> [BackendUserProfileDTO] {
        try await apiClient.request(
            "/v1/admin/users",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: listQueryItems(limit: limit)
        )
    }

    private func fetchReviewDTOs(status: String?, limit: Int) async throws -> [BackendReviewDTO] {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        return try await apiClient.request(
            "/v1/admin/reviews",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: queryItems
        )
    }

    private func uploadImages(_ images: [Data], preferredPath: String) async throws -> [UploadedAsset] {
        var assets: [UploadedAsset] = []
        for (index, imageData) in images.enumerated() {
            let basePath = preferredPath.replacingOccurrences(of: ".jpg", with: "")
            let targetPath = "\(basePath)_\(index).jpg"
            let asset = try await uploadSingleImage(imageData, preferredPath: targetPath)
            if let asset {
                assets.append(asset)
            }
        }
        return assets
    }

    private func uploadVideos(_ videos: [ProductVideoInput], preferredPath: String) async throws -> [UploadedAsset] {
        var assets: [UploadedAsset] = []
        let basePath = preferredPath.replacingOccurrences(of: ".mp4", with: "")
        for (index, video) in videos.enumerated() {
            // The backend accepts only mp4 and QuickTime; anything else
            // (e.g. m4v) is an MPEG-4 container and goes up as mp4.
            let isQuickTime = video.contentType == "video/quicktime"
            let contentType = isQuickTime ? "video/quicktime" : "video/mp4"
            let fileExtension = isQuickTime ? "mov" : "mp4"
            let targetPath = "\(basePath)_video_\(index).\(fileExtension)"
            let asset = try await uploadSingleMedia(video.data, preferredPath: targetPath, contentType: contentType)
            assets.append(asset)
        }
        return assets
    }

    private func uploadSingleImage(_ imageData: Data?, preferredPath: String) async throws -> UploadedAsset? {
        guard let imageData else { return nil }
        let asset = try await uploadSingleMedia(imageData, preferredPath: preferredPath, contentType: "image/jpeg")
        if let publicURL = URL(string: asset.publicURL) {
            primeImageCache(with: imageData, for: publicURL)
        }
        return asset
    }

    private func uploadSingleMedia(_ data: Data, preferredPath: String, contentType: String) async throws -> UploadedAsset {
        let folder = AdminUploadFolder(path: preferredPath)
        let fileName = preferredPath.split(separator: "/").last.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
            ?? "\(UUID().uuidString)"

        let signedUpload: BackendSignedUploadResponse = try await apiClient.request(
            "/v1/admin/media/upload-url",
            method: .post,
            body: BackendSignedUploadRequest(
                contentType: contentType,
                fileName: fileName,
                folder: folder.rawValue
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )

        try await upload(data: data, to: signedUpload.uploadURL, contentType: contentType)
        return UploadedAsset(objectPath: signedUpload.objectPath, publicURL: signedUpload.publicURL)
    }

    private func upload(data: Data, to uploadURL: URL, contentType: String) async throws {
        try QARuntime.validateServiceURL(uploadURL)
        var request = URLRequest(url: uploadURL)
        request.httpMethod = HTTPMethod.put.rawValue
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")

        if shouldAuthenticateMediaUpload(to: uploadURL) {
            if let token = try await FirebaseAuthTokenProvider.shared.currentIDToken(), !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            } else {
                throw BackendAPIError.unauthenticated
            }

            if let appCheckToken = await FirebaseAppCheckTokenProvider.shared.currentAppCheckToken(), !appCheckToken.isEmpty {
                request.setValue(appCheckToken, forHTTPHeaderField: "X-Firebase-AppCheck")
            }
        }

        let (_, response) = try await QARuntime.serviceSession.upload(for: request, from: data)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw AdminError.imageUploadFailed
        }
    }

    private func shouldAuthenticateMediaUpload(to uploadURL: URL) -> Bool {
        guard uploadURL.path.contains("/v1/admin/media/upload") else {
            return false
        }

        let backendBaseURL = BackendConfigurationService.shared.configuration.baseURL
        return uploadURL.host == backendBaseURL.host
    }

    private func primeImageCache(with imageData: Data, for publicURL: URL) {
#if canImport(UIKit)
        guard let image = UIImage(data: imageData) else {
            return
        }
        ImageCache.default.store(image, original: imageData, forKey: publicURL.absoluteString, toDisk: true)
#endif
    }

    private func deleteMedia(objectPath: String?, url: String?) async throws {
        var queryItems: [URLQueryItem] = []
        if let objectPath, !objectPath.isEmpty {
            queryItems.append(URLQueryItem(name: "objectPath", value: objectPath))
        }
        if let url, !url.isEmpty {
            queryItems.append(URLQueryItem(name: "url", value: url))
        }

        let _: BackendSuccessResponse = try await apiClient.request(
            "/v1/admin/media",
            method: .delete,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: queryItems
        )
    }

    private func cleanupUploadedAssets(_ assets: [UploadedAsset]) async {
        for asset in assets {
            try? await deleteMedia(objectPath: asset.objectPath, url: nil)
        }
    }

    private func cleanupImageURLs(_ urls: [String]) async {
        for url in urls where !url.isEmpty {
            try? await deleteMedia(objectPath: nil, url: url)
        }
    }

    private func currencyAmount(from value: Double) -> Int {
        Int(value.rounded())
    }

    private func listQueryItems(limit: Int?) -> [URLQueryItem]? {
        guard let limit else { return nil }
        return [URLQueryItem(name: "limit", value: String(limit))]
    }

    private func resolveProductSortOrder(id: String?, requestedSortOrder: Int?) async throws -> Int {
        if let requestedSortOrder {
            return requestedSortOrder
        }
        if let id, let currentProduct = try await fetchProductDTO(id: id) {
            return currentProduct.sortOrder
        }
        let products = try await fetchProductDTOs(limit: nil)
        return (products.map(\.sortOrder).max() ?? -1) + 1
    }

    private func normalizedPhoneDigits(_ phone: String?) -> String? {
        let digits = (phone ?? "").filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }
}

// MARK: - Input Models

public struct ProductInput {
    public var name: String
    public var description: String
    public var price: Double
    public var salePrice: Double?
    public var images: [Data]  // New images to upload
    public var videos: [ProductVideoInput]
    public var existingImageURLs: [String] = []  // Keep existing images
    public var existingImageColors: [String: String] = [:]
    public var newImageColors: [Int: String] = [:]
    public var existingProductVideoURLs: [String] = []
    public var videoURL: String?
    public var colors: [String]
    public var sizes: [ProductSize]
    public var stock: [String: Int]  // Size -> count
    public var expectedStock: [String: Int]?
    public var categoryId: String?
    public var isFeatured: Bool
    public var isNewArrival: Bool
    public var isActive: Bool = true
    public var externalUrl: String?  // Facebook post URL
    public var sortOrder: Int?
    /// Preorder ETA window; nil saves as a normal product.
    public var preorder: ProductPreorder?
    /// Edit only: image and video URLs the form showed when opened. Only
    /// these may be deleted from Storage on save. Nil deletes nothing.
    public var openedMediaURLs: [String]?

    public init() {
        self.name = ""
        self.description = ""
        self.price = 0
        self.salePrice = nil
        self.images = []
        self.videos = []
        self.existingImageURLs = []
        self.existingImageColors = [:]
        self.newImageColors = [:]
        self.existingProductVideoURLs = []
        self.videoURL = nil
        self.colors = []
        self.sizes = []
        self.stock = [:]
        self.categoryId = nil
        self.isFeatured = false
        self.isNewArrival = false
        self.isActive = true
        self.externalUrl = nil
        self.sortOrder = nil
        self.preorder = nil
        self.openedMediaURLs = nil
    }
}

public struct ProductVideoInput: Equatable, Sendable {
    public var data: Data
    public var fileExtension: String
    public var contentType: String

    public init(data: Data, fileExtension: String = "mp4", contentType: String = "video/mp4") {
        self.data = data
        self.fileExtension = fileExtension
        self.contentType = contentType
    }
}

// MARK: - Admin Product Model (includes stock & active status)

public struct AdminProduct: Identifiable {
    public let isSupplierManaged: Bool
    public let id: String
    public let name: String
    public let description: String
    public let price: Double
    public let salePrice: Double?
    public let images: [String]
    public let imageColors: [String: String]
    public let productVideoURLs: [String]
    public let videoURL: String?
    public let colors: [String]
    public let sizes: [String]
    public let stock: [String: Int]
    public let categoryId: String?
    public let isFeatured: Bool
    public let isNewArrival: Bool
    public let isActive: Bool
    public let createdAt: Date?
    public let externalUrl: String?
    public let sortOrder: Int
    public let preorder: ProductPreorder?

    fileprivate init(dto: BackendProductDTO) {
        self.isSupplierManaged = dto.isSupplierManaged
        self.id = dto.id
        self.name = dto.name
        self.description = dto.description
        self.price = Double(dto.price)
        self.salePrice = dto.salePrice.map(Double.init)
        let sortedMedia = dto.images.sorted { $0.sortOrder < $1.sortOrder }
        self.images = sortedMedia.filter { !$0.isVideo }.map(\.url)
        self.imageColors = sortedMedia
            .filter { !$0.isVideo }
            .reduce(into: [String: String]()) { result, image in
                guard let color = image.color?.trimmingCharacters(in: .whitespacesAndNewlines), !color.isEmpty else {
                    return
                }
                result[image.url] = color
            }
        self.productVideoURLs = sortedMedia.filter(\.isVideo).map(\.url)
        self.videoURL = dto.videoURL
        self.colors = dto.colors
        self.sizes = dto.sizes
        self.stock = dto.stock
        self.categoryId = dto.categoryId
        self.isFeatured = dto.featured
        self.isNewArrival = dto.isNewArrival
        self.isActive = dto.status.lowercased() == "active"
        self.createdAt = dto.createdAt
        self.externalUrl = dto.externalURL
        self.sortOrder = dto.sortOrder
        self.preorder = dto.preorder
    }

    public init(id: String, data: [String: Any]) {
        self.isSupplierManaged = data["isSupplierManaged"] as? Bool ?? false
        self.id = id
        self.name = data["name"] as? String ?? ""
        self.description = data["description"] as? String ?? ""
        self.price = data["price"] as? Double ?? 0
        self.salePrice = data["salePrice"] as? Double
        self.images = data["images"] as? [String] ?? []
        self.imageColors = [:]
        self.productVideoURLs = []
        self.videoURL = data["videoUrl"] as? String ?? data["videoURL"] as? String
        self.colors = data["colors"] as? [String] ?? []
        self.sizes = data["sizes"] as? [String] ?? []
        self.stock = data["stock"] as? [String: Int] ?? [:]
        self.categoryId = data["categoryId"] as? String
        self.isFeatured = data["featured"] as? Bool ?? false
        self.isNewArrival = data["isNew"] as? Bool ?? false
        if let status = data["status"] as? String {
            self.isActive = status.lowercased() == "active"
        } else {
            self.isActive = data["active"] as? Bool ?? true
        }
        self.createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
        self.externalUrl = data["externalUrl"] as? String
        self.sortOrder = data["sortOrder"] as? Int ?? 0
        if let preorderData = data["preorder"] as? [String: Any],
           let etaMinDays = preorderData["etaMinDays"] as? Int,
           let etaMaxDays = preorderData["etaMaxDays"] as? Int {
            self.preorder = ProductPreorder(etaMinDays: etaMinDays, etaMaxDays: etaMaxDays)
        } else {
            self.preorder = nil
        }
    }

    public var totalStock: Int {
        stock.values.reduce(0, +)
    }

    public var isOutOfStock: Bool {
        totalStock == 0
    }

    public var isLowStock: Bool {
        totalStock > 0 && totalStock <= 5
    }
}

// MARK: - Errors

public enum AdminError: LocalizedError {
    case productNotFound
    case productDeleted
    case categoryAlreadyExists
    case videoTooLarge
    case videoTypeNotSupported
    case imageUploadFailed
    case unauthorized
    case invalidSeedManifest

    public var errorDescription: String? {
        switch self {
        case .productNotFound:
            return "Бүтээгдэхүүн олдсонгүй"
        case .productDeleted:
            return "Энэ бараа устгагдсан байна"
        case .categoryAlreadyExists:
            return "Ийм ID-тай ангилал аль хэдийн байна. Өөр ID оруулна уу."
        case .videoTooLarge:
            return "Видео хэт том байна (30MB-аас бага байх ёстой)"
        case .videoTypeNotSupported:
            return "Зөвхөн MP4 эсвэл MOV видео оруулна уу"
        case .imageUploadFailed:
            return "Зураг оруулахад алдаа гарлаа"
        case .unauthorized:
            return "Эрх хүрэхгүй байна"
        case .invalidSeedManifest:
            return "Seed manifest JSON буруу байна"
        }
    }
}

// MARK: - Campaign Input Model

public struct CampaignInput {
    public var title: String
    public var subtitle: String?
    public var imageData: Data?  // New image to upload
    public var existingImageURL: String?  // Keep existing image
    public var videoURL: String?
    public var ctaText: String
    public var linkType: CampaignLinkType
    public var linkId: String?
    public var externalURL: String?
    public var isActive: Bool
    public var sortOrder: Int

    public init() {
        self.title = ""
        self.subtitle = nil
        self.imageData = nil
        self.existingImageURL = nil
        self.videoURL = nil
        self.ctaText = "ҮЗЭХ"
        self.linkType = .none
        self.linkId = nil
        self.externalURL = nil
        self.isActive = true
        self.sortOrder = 0
    }
}

// MARK: - Admin Campaign Model

public struct AdminCampaign: Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let imageURL: String?
    public let videoURL: String?
    public let ctaText: String
    public let linkType: CampaignLinkType
    public let linkId: String?
    public let externalURL: String?
    public let isActive: Bool
    public let sortOrder: Int
    public let createdAt: Date?

    fileprivate init(dto: BackendCampaignDTO) {
        self.id = dto.id
        self.title = dto.title
        self.subtitle = dto.subtitle
        self.imageURL = dto.imageURL
        self.videoURL = dto.videoURL
        self.ctaText = dto.ctaText ?? "ҮЗЭХ"
        self.linkType = dto.linkType.toCampaignLinkType()
        self.linkId = dto.linkId
        self.externalURL = dto.externalURL
        self.isActive = dto.isActive
        self.sortOrder = dto.sortOrder
        self.createdAt = dto.createdAt
    }

    public init(id: String, data: [String: Any]) {
        self.id = id
        self.title = data["title"] as? String ?? ""
        self.subtitle = data["subtitle"] as? String
        self.imageURL = data["imageURL"] as? String
        self.videoURL = data["videoURL"] as? String
        self.ctaText = data["ctaText"] as? String ?? "ҮЗЭХ"
        self.linkType = CampaignLinkType(rawValue: data["linkType"] as? String ?? "") ?? .none
        self.linkId = data["linkId"] as? String
        self.externalURL = data["externalUrl"] as? String
        self.isActive = data["isActive"] as? Bool ?? true
        self.sortOrder = data["sortOrder"] as? Int ?? 0
        self.createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
    }
}

// MARK: - Admin Order Model

public struct AdminOrder: Identifiable {
    public let id: String
    public let userId: String?
    public let phone: String
    public let address: String
    public let items: [AdminOrderItem]
    public let total: Double
    public let status: OrderStatus
    public let paymentMethod: String
    public let paymentStatus: PaymentStatus
    public let refundRequest: AdminRefundRequest?
    public let createdAt: Date?
    public let handoffCode: String?
    public let handoffStatus: String?
    public let deliveryStatusExternal: String?
    public let deliveryStatusSource: String?

    fileprivate init(dto: BackendOrderDTO) {
        self.id = dto.id
        self.userId = dto.userId
        self.phone = dto.phone
        self.address = dto.deliveryAddress?.formatted ?? dto.deliveryAddress?.formattedAddress ?? ""
        self.items = dto.items.map(AdminOrderItem.init(dto:))
        self.total = Double(dto.total)
        self.status = dto.status.toOrderStatus()
        self.paymentMethod = dto.paymentMethod
        self.paymentStatus = dto.paymentStatus.toPaymentStatus()
        self.refundRequest = dto.refundRequest.map(AdminRefundRequest.init(dto:))
        self.createdAt = dto.createdAt
        self.handoffCode = dto.deliveryJob?.handoff?.handoffCode
        self.handoffStatus = dto.deliveryJob?.handoff?.status
        self.deliveryStatusExternal = dto.deliveryJob?.status
        self.deliveryStatusSource = dto.deliveryJob?.provider
    }

    public init(id: String, data: [String: Any]) {
        self.id = id
        self.userId = data["userId"] as? String
        self.phone = data["phone"] as? String ?? ""
        self.address = data["address"] as? String ?? ""

        let itemsData = data["items"] as? [[String: Any]] ?? []
        self.items = itemsData.map { AdminOrderItem(data: $0) }

        self.total = data["total"] as? Double ?? 0
        self.status = OrderStatus(rawValue: data["status"] as? String ?? "pending") ?? .pending
        self.paymentMethod = data["paymentMethod"] as? String ?? ""
        self.paymentStatus = PaymentStatus(rawValue: data["paymentStatus"] as? String ?? "pending") ?? .pending
        self.refundRequest = nil
        self.createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
        self.handoffCode = data["handoffCode"] as? String
        self.handoffStatus = data["handoffStatus"] as? String
        self.deliveryStatusExternal = data["deliveryStatusExternal"] as? String
        self.deliveryStatusSource = data["deliveryStatusSource"] as? String
    }
}

public struct AdminOrderItem: Identifiable {
    public var id: String {
        "\(productId)::\(size)::\(color ?? "")"
    }

    public let productId: String
    public let productName: String
    public let lineCode: String
    public let size: String
    public let color: String?
    public let quantity: Int
    public let price: Double
    /// True when the item was bought as a preorder (goods arrive later).
    public let preorder: Bool

    fileprivate init(dto: BackendOrderItemDTO) {
        self.productId = dto.productId
        self.productName = dto.productName
        self.lineCode = dto.lineCode ?? "\(dto.productId)-\(dto.size.uppercased())"
        self.size = dto.size
        self.color = dto.color
        self.quantity = dto.quantity
        self.price = Double(dto.unitPrice)
        self.preorder = dto.preorder ?? false
    }

    public init(data: [String: Any]) {
        self.productId = data["productId"] as? String ?? ""
        self.productName = data["productName"] as? String ?? ""
        self.lineCode = (data["lineCode"] as? String) ?? "\(self.productId)-\((data["size"] as? String ?? "").uppercased())"
        self.size = data["size"] as? String ?? ""
        self.color = data["color"] as? String
        self.quantity = data["quantity"] as? Int ?? 1
        self.price = data["price"] as? Double ?? 0
        self.preorder = data["preorder"] as? Bool ?? false
    }
}

// MARK: - Dashboard Stats Model

public struct DashboardStats {
    public let totalRevenue: Double
    public let monthRevenue: Double
    public let todayRevenue: Double
    public let totalOrders: Int
    public let todayOrders: Int
    public let pendingOrders: Int
    public let productCount: Int
    public let userCount: Int
    public let orderStatusCounts: [String: Int]
}

public struct AdminProductSalesInsight: Hashable, Sendable, Identifiable {
    public let productId: String
    public let name: String
    public let imageUrl: String?
    public let quantitySold: Int
    public let revenue: Double

    public var id: String { productId }

    fileprivate init(dto: BackendProductSalesInsightDTO) {
        self.productId = dto.productId
        self.name = dto.name
        self.imageUrl = dto.imageUrl
        self.quantitySold = dto.quantitySold
        self.revenue = Double(dto.revenue)
    }
}

public struct AdminProductStockInsight: Hashable, Sendable, Identifiable {
    public let productId: String
    public let name: String
    public let imageUrl: String?
    public let totalStock: Int
    public let outOfStockSizes: [String]

    public var id: String { productId }

    fileprivate init(dto: BackendProductStockInsightDTO) {
        self.productId = dto.productId
        self.name = dto.name
        self.imageUrl = dto.imageUrl
        self.totalStock = dto.totalStock
        self.outOfStockSizes = dto.outOfStockSizes
    }
}

public struct AdminProductRatingInsight: Hashable, Sendable, Identifiable {
    public let productId: String
    public let name: String
    public let averageRating: Double
    public let reviewCount: Int

    public var id: String { productId }

    fileprivate init(dto: BackendProductRatingInsightDTO) {
        self.productId = dto.productId
        self.name = dto.name
        self.averageRating = dto.averageRating
        self.reviewCount = dto.reviewCount
    }
}

public struct AdminProductNameRef: Hashable, Sendable, Identifiable {
    public let productId: String
    public let name: String

    public var id: String { productId }

    fileprivate init(dto: BackendProductNameRefDTO) {
        self.productId = dto.productId
        self.name = dto.name
    }
}

public struct AdminProductInsights: Hashable, Sendable {
    public let windowDays: Int
    public let paidOrders: Int
    public let unitsSold: Int
    public let revenue: Double
    public let topProducts: [AdminProductSalesInsight]
    public let outOfStock: [AdminProductStockInsight]
    public let lowStock: [AdminProductStockInsight]
    public let staleProductCount: Int
    public let staleProducts: [AdminProductNameRef]
    public let bestRated: [AdminProductRatingInsight]
    public let worstRated: [AdminProductRatingInsight]

    fileprivate init(dto: BackendProductInsightsDTO) {
        self.windowDays = dto.windowDays
        self.paidOrders = dto.paidOrders
        self.unitsSold = dto.unitsSold
        self.revenue = Double(dto.revenue)
        self.topProducts = dto.topProducts.map(AdminProductSalesInsight.init)
        self.outOfStock = dto.outOfStock.map(AdminProductStockInsight.init)
        self.lowStock = dto.lowStock.map(AdminProductStockInsight.init)
        self.staleProductCount = dto.staleProductCount
        self.staleProducts = dto.staleProducts.map(AdminProductNameRef.init)
        self.bestRated = dto.bestRated.map(AdminProductRatingInsight.init)
        self.worstRated = dto.worstRated.map(AdminProductRatingInsight.init)
    }
}

public struct AdminStoreTrend: Hashable, Sendable {
    public let windowDays: Int
    public let currentRevenue: Double
    public let previousRevenue: Double
    public let currentOrders: Int
    public let previousOrders: Int
    public let currentAverageOrderValue: Double
    public let previousAverageOrderValue: Double

    fileprivate init(dto: BackendStoreTrendDTO) {
        self.windowDays = dto.windowDays
        self.currentRevenue = Double(dto.currentRevenue)
        self.previousRevenue = Double(dto.previousRevenue)
        self.currentOrders = dto.currentOrders
        self.previousOrders = dto.previousOrders
        self.currentAverageOrderValue = Double(dto.currentAverageOrderValue)
        self.previousAverageOrderValue = Double(dto.previousAverageOrderValue)
    }
}

public struct AdminExchangeRate: Hashable, Sendable, Identifiable {
    public let currency: String
    public let midRate: Double
    public let buyRate: Double?
    public let sellRate: Double?

    public var id: String { currency }

    fileprivate init(dto: BackendExchangeRateDTO) {
        self.currency = dto.currency
        self.midRate = dto.midRate
        self.buyRate = dto.buyRate
        self.sellRate = dto.sellRate
    }
}

public struct AdminMacroIndicator: Hashable, Sendable, Identifiable {
    public let code: String
    public let year: Int
    public let value: Double
    public let previousYear: Int?
    public let previousValue: Double?

    public var id: String { code }

    fileprivate init(dto: BackendMacroIndicatorDTO) {
        self.code = dto.code
        self.year = dto.year
        self.value = dto.value
        self.previousYear = dto.previousYear
        self.previousValue = dto.previousValue
    }
}

public struct AdminMarketInsights: Hashable, Sendable {
    public let storeTrend: AdminStoreTrend
    public let exchangeRates: [AdminExchangeRate]
    public let ratesSource: String?
    public let macro: [AdminMacroIndicator]
    public let macroSource: String?

    fileprivate init(dto: BackendMarketInsightsDTO) {
        self.storeTrend = AdminStoreTrend(dto: dto.storeTrend)
        self.exchangeRates = dto.exchangeRates.map(AdminExchangeRate.init)
        self.ratesSource = dto.ratesSource
        self.macro = dto.macro.map(AdminMacroIndicator.init)
        self.macroSource = dto.macroSource
    }
}

public struct AdminDashboardOverview: Hashable, Sendable {
    public let activeProducts: Int
    public let draftProducts: Int
    public let archivedProducts: Int
    public let ordersByStatus: [String: Int]
    public let paymentsByStatus: [String: Int]
    public let deliveriesByStatus: [String: Int]
    public let revenue: AdminRevenueSummary
    public let reviews: AdminReviewSummary
    public let feedback: AdminFeedbackSummary
    public let productInsights: AdminProductInsights?
    public let marketInsights: AdminMarketInsights?

    fileprivate init(dto: BackendAdminDashboardDTO) {
        self.activeProducts = dto.activeProducts
        self.draftProducts = dto.draftProducts
        self.archivedProducts = dto.archivedProducts
        self.ordersByStatus = dto.ordersByStatus.asDictionary
        self.paymentsByStatus = dto.paymentsByStatus.asDictionary
        self.deliveriesByStatus = dto.deliveriesByStatus.asDictionary
        self.revenue = AdminRevenueSummary(dto: dto.revenue)
        self.reviews = AdminReviewSummary(dto: dto.reviews)
        self.feedback = AdminFeedbackSummary(dto: dto.feedback)
        self.productInsights = dto.productInsights.map(AdminProductInsights.init)
        self.marketInsights = dto.marketInsights.map(AdminMarketInsights.init)
    }

    public var totalOrders: Int {
        ordersByStatus.values.reduce(0, +)
    }

    public var pendingOrders: Int {
        ordersByStatus[OrderStatus.pending.rawValue, default: 0]
    }

    public var actionablePayments: Int {
        paymentsByStatus[PaymentStatus.pending.rawValue, default: 0]
        + paymentsByStatus[PaymentStatus.awaitingPayment.rawValue, default: 0]
    }
}

public struct AdminRevenueSummary: Hashable, Sendable {
    public let gross: Double
    public let paid: Double
    public let refunded: Double

    fileprivate init(dto: BackendRevenueSummaryDTO) {
        self.gross = Double(dto.gross)
        self.paid = Double(dto.paid)
        self.refunded = Double(dto.refunded)
    }
}

public struct AdminReviewSummary: Hashable, Sendable {
    public let pending: Int
    public let approved: Int
    public let rejected: Int

    fileprivate init(dto: BackendReviewStatusCountsDTO) {
        self.pending = dto.pending
        self.approved = dto.approved
        self.rejected = dto.rejected
    }
}

// MARK: - Chart Data Models

public struct ChartDataPoint: Identifiable {
    public let id = UUID()
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct DailyOrderData: Identifiable {
    public let id = UUID()
    public let date: Date
    public let count: Int

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public struct TopProduct: Identifiable {
    public let id: String
    public let name: String
    public let quantitySold: Int
    public let revenue: Double

    public init(id: String, name: String, quantitySold: Int, revenue: Double) {
        self.id = id
        self.name = name
        self.quantitySold = quantitySold
        self.revenue = revenue
    }
}

public struct DuplicateProductCandidate: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let createdAt: Date
    public let primaryImageURL: String?

    fileprivate init(dto: BackendDuplicateProductCandidateDTO) {
        self.id = dto.id
        self.name = dto.name
        self.createdAt = dto.createdAt
        self.primaryImageURL = dto.primaryImageURL
    }
}

public struct DuplicateProductGroup: Hashable, Sendable {
    public let key: String
    public let products: [DuplicateProductCandidate]

    fileprivate init(dto: BackendDuplicateProductGroupDTO) {
        self.key = dto.key
        self.products = dto.products.map(DuplicateProductCandidate.init(dto:))
    }
}

public struct DuplicateProductReport: Hashable, Sendable {
    public let totalProducts: Int
    public let duplicateGroups: [DuplicateProductGroup]
    public let generatedAt: Date

    fileprivate init(dto: BackendDuplicateProductReportDTO) {
        self.totalProducts = dto.totalProducts
        self.duplicateGroups = dto.duplicateGroups.map(DuplicateProductGroup.init(dto:))
        self.generatedAt = dto.generatedAt
    }
}

public struct DeleteDuplicateProductsResult: Hashable, Sendable {
    public let deleted: Int
    public let storageObjectsDeleted: Int

    public init(deleted: Int, storageObjectsDeleted: Int) {
        self.deleted = deleted
        self.storageObjectsDeleted = storageObjectsDeleted
    }
}

public struct AdminSearchReindexResult: Hashable, Sendable {
    public let indexed: Int

    public init(indexed: Int) {
        self.indexed = indexed
    }
}

public struct AdminDeliveryMetadataSyncResult: Hashable, Sendable {
    public let districtsSynced: Int
    public let khoroosSynced: Int

    public init(districtsSynced: Int, khoroosSynced: Int) {
        self.districtsSynced = districtsSynced
        self.khoroosSynced = khoroosSynced
    }
}

public struct AdminPaymentReconciliationResult: Hashable, Sendable {
    public let checked: Int
    public let finalized: Int

    public init(checked: Int, finalized: Int) {
        self.checked = checked
        self.finalized = finalized
    }
}

public struct UserOrderSummary: Sendable, Equatable {
    public let orderCount: Int
    public let totalSpent: Double
    public let latestOrderAt: Date?

    public init(orderCount: Int, totalSpent: Double, latestOrderAt: Date?) {
        self.orderCount = orderCount
        self.totalSpent = totalSpent
        self.latestOrderAt = latestOrderAt
    }
}

public struct AdminReviewRecord: Identifiable, Hashable, Sendable {
    public let id: String
    public let productId: String
    public let userId: String
    public let userName: String
    public let rating: Int
    public let title: String?
    public let comment: String?
    public let createdAt: Date
    public let isVerifiedPurchase: Bool
    public let status: String

    fileprivate init(dto: BackendReviewDTO) {
        self.id = dto.id
        self.productId = dto.productId
        self.userId = dto.userId
        self.userName = dto.userName
        self.rating = dto.rating
        self.title = dto.title
        self.comment = dto.comment
        self.createdAt = dto.createdAt
        self.isVerifiedPurchase = dto.isVerifiedPurchase
        self.status = dto.status
    }
}

public struct AdminFeedbackRecord: Identifiable, Hashable, Sendable {
    public let id: String
    public let userId: String
    public let type: String
    public let message: String
    public let npsRating: Int?
    public let createdAt: Date
    public let appVersion: String?
    public let deviceInfo: String?

    fileprivate init(dto: BackendFeedbackItemDTO) {
        self.id = dto.id
        self.userId = dto.userId
        self.type = dto.type
        self.message = dto.message
        self.npsRating = dto.npsRating
        self.createdAt = dto.createdAt
        self.appVersion = dto.appVersion
        self.deviceInfo = dto.deviceInfo
    }
}

public struct AdminFeedbackSummary: Hashable, Sendable {
    public let total: Int
    public let bugs: Int
    public let featureRequests: Int
    public let general: Int
    public let npsResponses: Int
    public let npsScore: Int

    fileprivate init(dto: BackendFeedbackSummaryDTO) {
        self.total = dto.total
        self.bugs = dto.bugs
        self.featureRequests = dto.featureRequests
        self.general = dto.general
        self.npsResponses = dto.npsResponses
        self.npsScore = dto.npsScore
    }
}

public struct AdminFeedbackListResponse: Hashable, Sendable {
    public let items: [AdminFeedbackRecord]
    public let summary: AdminFeedbackSummary
}

public struct AdminAuditLogRecord: Identifiable, Hashable, Sendable {
    public let id: String
    public let actorUid: String
    public let actorRole: String
    public let action: String
    public let targetType: String
    public let targetId: String
    public let payload: [String: String]
    public let createdAt: Date

    fileprivate init(dto: BackendAuditLogDTO) {
        self.id = dto.id
        self.actorUid = dto.actorUid
        self.actorRole = dto.actorRole
        self.action = dto.action
        self.targetType = dto.targetType
        self.targetId = dto.targetId
        self.payload = dto.payload
        self.createdAt = dto.createdAt
    }
}

public struct AdminMobileAppConfig: Hashable, Sendable {
    public let minimumAppVersion: String
    public let latestAppVersion: String
    public let forceUpdate: Bool
    public let algoliaAppId: String
    public let algoliaSearchApiKey: String
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        minimumAppVersion: String,
        latestAppVersion: String,
        forceUpdate: Bool,
        algoliaAppId: String,
        algoliaSearchApiKey: String,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.minimumAppVersion = minimumAppVersion
        self.latestAppVersion = latestAppVersion
        self.forceUpdate = forceUpdate
        self.algoliaAppId = algoliaAppId
        self.algoliaSearchApiKey = algoliaSearchApiKey
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    fileprivate init(dto: BackendMobileAppConfigDTO) {
        self.minimumAppVersion = dto.minimumAppVersion
        self.latestAppVersion = dto.latestAppVersion
        self.forceUpdate = dto.forceUpdate
        self.algoliaAppId = dto.algoliaAppId
        self.algoliaSearchApiKey = dto.algoliaSearchApiKey
        self.createdAt = dto.createdAt
        self.updatedAt = dto.updatedAt
    }
}

public struct AdminMobileAppConfigInput: Hashable, Sendable {
    public var minimumAppVersion: String
    public var latestAppVersion: String
    public var forceUpdate: Bool
    public var algoliaAppId: String
    public var algoliaSearchApiKey: String

    public init(
        minimumAppVersion: String = "",
        latestAppVersion: String = "",
        forceUpdate: Bool = false,
        algoliaAppId: String = "",
        algoliaSearchApiKey: String = ""
    ) {
        self.minimumAppVersion = minimumAppVersion
        self.latestAppVersion = latestAppVersion
        self.forceUpdate = forceUpdate
        self.algoliaAppId = algoliaAppId
        self.algoliaSearchApiKey = algoliaSearchApiKey
    }

    public init(config: AdminMobileAppConfig) {
        self.minimumAppVersion = config.minimumAppVersion
        self.latestAppVersion = config.latestAppVersion
        self.forceUpdate = config.forceUpdate
        self.algoliaAppId = config.algoliaAppId
        self.algoliaSearchApiKey = config.algoliaSearchApiKey
    }
}

public enum AdminNotificationType: String, CaseIterable, Sendable {
    case orderUpdate = "order_update"
    case promotion = "promotion"
    case newArrival = "new_arrival"
    case system = "system"

    public var displayName: String {
        switch self {
        case .orderUpdate: return "Захиалгын шинэчлэлт"
        case .promotion: return "Урамшуулал"
        case .newArrival: return "Шинэ ирэлт"
        case .system: return "Систем"
        }
    }
}

public struct AdminNotificationSendInput: Hashable, Sendable {
    public var userId: String
    public var type: AdminNotificationType
    public var title: String
    public var body: String
    public var payload: [String: String]

    public init(
        userId: String = "",
        type: AdminNotificationType = .system,
        title: String = "",
        body: String = "",
        payload: [String: String] = [:]
    ) {
        self.userId = userId
        self.type = type
        self.title = title
        self.body = body
        self.payload = payload
    }
}

public struct AdminNotificationSendResult: Hashable, Sendable {
    public let id: String
    public let userId: String
    public let type: AdminNotificationType
    public let title: String
    public let body: String
    public let createdAt: Date
    public let successCount: Int
    public let failureCount: Int
    public let skippedByPreference: Bool

    public init(
        id: String,
        userId: String,
        type: AdminNotificationType,
        title: String,
        body: String,
        createdAt: Date,
        successCount: Int,
        failureCount: Int,
        skippedByPreference: Bool
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.successCount = successCount
        self.failureCount = failureCount
        self.skippedByPreference = skippedByPreference
    }

    fileprivate init(dto: BackendAdminNotificationResponse) {
        self.id = dto.notification.id
        self.userId = dto.notification.userId
        self.type = AdminNotificationType(rawValue: dto.notification.type) ?? .system
        self.title = dto.notification.title
        self.body = dto.notification.body
        self.createdAt = dto.notification.createdAt
        self.successCount = dto.successCount
        self.failureCount = dto.failureCount
        self.skippedByPreference = dto.skippedByPreference ?? false
    }
}

public struct AdminRefundRequest: Hashable, Sendable {
    public let orderId: String
    public let requestedBy: String
    public let reason: String
    public let notes: String?
    public let amount: Double?
    public let externalReference: String?
    public let status: String
    public let createdAt: Date
    public let confirmedAt: Date?

    public init(
        orderId: String,
        requestedBy: String,
        reason: String,
        notes: String?,
        amount: Double?,
        externalReference: String?,
        status: String,
        createdAt: Date,
        confirmedAt: Date?
    ) {
        self.orderId = orderId
        self.requestedBy = requestedBy
        self.reason = reason
        self.notes = notes
        self.amount = amount
        self.externalReference = externalReference
        self.status = status
        self.createdAt = createdAt
        self.confirmedAt = confirmedAt
    }

    fileprivate init(dto: BackendRefundRequestDTO) {
        self.orderId = dto.orderId
        self.requestedBy = dto.requestedBy
        self.reason = dto.reason
        self.notes = dto.notes
        self.amount = dto.amount.map(Double.init)
        self.externalReference = dto.externalReference
        self.status = dto.status
        self.createdAt = dto.createdAt
        self.confirmedAt = dto.confirmedAt
    }
}

public struct AdminRefundRequestInput: Hashable, Sendable {
    public var orderId: String
    public var reason: String
    public var notes: String?
    public var amount: Int
    public var externalReference: String?

    public init(
        orderId: String = "",
        reason: String = "",
        notes: String? = nil,
        amount: Int,
        externalReference: String? = nil
    ) {
        self.orderId = orderId
        self.reason = reason
        self.notes = notes
        self.amount = amount
        self.externalReference = externalReference
    }

    // Refunds are whole tugriks. Reject ambiguous separators before submission.
    public static func parseAmount(_ text: String, maximum: Double) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let amount = Int(digits), amount > 0, Double(amount) <= maximum else { return nil }
        return amount
    }
}

public struct AdminSeedJobResult: Hashable, Sendable {
    public let categoriesUpserted: Int
    public let productsUpserted: Int
    public let campaignsUpserted: Int
    public let deliveryMetadataSynced: Int
    public let bootstrapAdminsUpdated: Int
    public let reindexedProducts: Int
    public let startedAt: Date
    public let completedAt: Date

    public init(
        categoriesUpserted: Int,
        productsUpserted: Int,
        campaignsUpserted: Int,
        deliveryMetadataSynced: Int,
        bootstrapAdminsUpdated: Int,
        reindexedProducts: Int,
        startedAt: Date,
        completedAt: Date
    ) {
        self.categoriesUpserted = categoriesUpserted
        self.productsUpserted = productsUpserted
        self.campaignsUpserted = campaignsUpserted
        self.deliveryMetadataSynced = deliveryMetadataSynced
        self.bootstrapAdminsUpdated = bootstrapAdminsUpdated
        self.reindexedProducts = reindexedProducts
        self.startedAt = startedAt
        self.completedAt = completedAt
    }

    fileprivate init(dto: BackendSeedJobResultDTO) {
        self.categoriesUpserted = dto.categoriesUpserted
        self.productsUpserted = dto.productsUpserted
        self.campaignsUpserted = dto.campaignsUpserted
        self.deliveryMetadataSynced = dto.deliveryMetadataSynced
        self.bootstrapAdminsUpdated = dto.bootstrapAdminsUpdated
        self.reindexedProducts = dto.reindexedProducts
        self.startedAt = dto.startedAt
        self.completedAt = dto.completedAt
    }
}

// MARK: - Backend DTOs

private struct UploadedAsset: Sendable {
    let objectPath: String
    let publicURL: String
}

private enum AdminUploadFolder: String, Sendable {
    case products
    case campaigns
    case avatars

    init(path: String) {
        let folder = path.split(separator: "/").first?.lowercased()
        self = AdminUploadFolder(rawValue: folder ?? "") ?? .products
    }
}

private struct BackendSuccessResponse: Decodable, Sendable {
    let ok: Bool
}

private struct BackendSeedJobResultDTO: Decodable, Sendable {
    let categoriesUpserted: Int
    let productsUpserted: Int
    let campaignsUpserted: Int
    let deliveryMetadataSynced: Int
    let bootstrapAdminsUpdated: Int
    let reindexedProducts: Int
    let startedAt: Date
    let completedAt: Date
}

private struct BackendSignedUploadRequest: Encodable, Sendable {
    let contentType: String
    let fileName: String
    let folder: String
}

private struct BackendSignedUploadResponse: Decodable, Sendable {
    let objectPath: String
    let uploadURL: URL
    let publicURL: String
    let expiresAt: Date

    private enum CodingKeys: String, CodingKey {
        case objectPath
        case uploadURL = "uploadUrl"
        case publicURL = "publicUrl"
        case expiresAt
    }
}

private struct BackendSeedManifestDocument: Encodable, Sendable {
    let root: [String: BackendSeedJSONValue]

    init(json: String) throws {
        guard let data = json.data(using: .utf8) else {
            throw AdminError.invalidSeedManifest
        }

        let rawValue: Any
        do {
            rawValue = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw AdminError.invalidSeedManifest
        }

        guard let dictionary = rawValue as? [String: Any] else {
            throw AdminError.invalidSeedManifest
        }

        self.root = try encodeJSONObject(dictionary)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(root)
    }
}

private enum BackendSeedJSONValue: Encodable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([BackendSeedJSONValue])
    case object([String: BackendSeedJSONValue])

    init(any: Any) throws {
        switch any {
        case is NSNull:
            self = .null
        case let value as Bool:
            self = .bool(value)
        case let value as Int:
            self = .int(value)
        case let value as Double:
            if value.rounded() == value {
                self = .int(Int(value))
            } else {
                self = .double(value)
            }
        case let value as String:
            self = .string(value)
        case let value as [Any]:
            self = .array(try value.map(Self.init(any:)))
        case let value as [String: Any]:
            self = .object(try encodeJSONObject(value))
        default:
            throw AdminError.invalidSeedManifest
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }
}

private func encodeJSONObject(_ value: [String: Any]) throws -> [String: BackendSeedJSONValue] {
    var result: [String: BackendSeedJSONValue] = [:]
    for (key, nestedValue) in value {
        result[key] = try BackendSeedJSONValue(any: nestedValue)
    }
    return result
}

private struct BackendProductImageDTO: Decodable, Sendable {
    let url: String
    let color: String?
    let isVideo: Bool
    let sortOrder: Int

    private enum CodingKeys: String, CodingKey {
        case url
        case imageURL
        case imageUrl
        case color
        case isVideo
        case sortOrder
    }

    init(from decoder: Decoder) throws {
        let singleValueContainer = try? decoder.singleValueContainer()
        if let url = try? singleValueContainer?.decode(String.self) {
            self.url = url
            self.color = nil
            self.isVideo = false
            self.sortOrder = 0
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let url = try container.decodeIfPresent(String.self, forKey: .url)
                ?? container.decodeIfPresent(String.self, forKey: .imageURL)
                ?? container.decodeIfPresent(String.self, forKey: .imageUrl)
        else {
            throw DecodingError.keyNotFound(
                CodingKeys.url,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing product image URL")
            )
        }

        self.url = url
        self.color = try container.decodeIfPresent(String.self, forKey: .color)
        self.isVideo = try container.decodeIfPresent(Bool.self, forKey: .isVideo) ?? false
        self.sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }
}

private struct BackendProductDTO: Decodable, Sendable {
    let isSupplierManaged: Bool
    let id: String
    let name: String
    let description: String
    let price: Int
    let salePrice: Int?
    let images: [BackendProductImageDTO]
    let videoURL: String?
    let colors: [String]
    let sizes: [String]
    var stock: [String: Int]
    let categoryId: String?
    let featured: Bool
    let isNewArrival: Bool
    let status: String
    let externalURL: String?
    let sortOrder: Int
    let preorder: ProductPreorder?
    let createdAt: Date
    let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case isSupplierManaged
        case id
        case name
        case description
        case price
        case salePrice
        case images
        case videoURL = "videoUrl"
        case legacyVideoURL = "videoURL"
        case preorder
        case colors
        case sizes
        case stock
        case categoryId
        case featured
        case isFeatured
        case isNewArrival
        case isNew
        case status
        case active
        case isActive
        case externalURL = "externalUrl"
        case legacyExternalURL = "externalURL"
        case sortOrder
        case createdAt
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        isSupplierManaged = try container.decodeIfPresent(Bool.self, forKey: .isSupplierManaged) ?? false
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        price = try container.decode(FlexibleInt.self, forKey: .price).value
        salePrice = try container.decodeIfPresent(FlexibleInt.self, forKey: .salePrice)?.value
        images = try container.decodeIfPresent([BackendProductImageDTO].self, forKey: .images) ?? []
        videoURL = try container.decodeIfPresent(String.self, forKey: .videoURL)
            ?? container.decodeIfPresent(String.self, forKey: .legacyVideoURL)
        colors = try container.decodeIfPresent([String].self, forKey: .colors) ?? []
        sizes = try container.decodeIfPresent([String].self, forKey: .sizes) ?? []
        stock = try container.decodeIfPresent([String: Int].self, forKey: .stock) ?? [:]
        categoryId = try container.decodeIfPresent(String.self, forKey: .categoryId)
        featured = try container.decodeIfPresent(Bool.self, forKey: .featured)
            ?? container.decodeIfPresent(Bool.self, forKey: .isFeatured)
            ?? false
        isNewArrival = try container.decodeIfPresent(Bool.self, forKey: .isNewArrival)
            ?? container.decodeIfPresent(Bool.self, forKey: .isNew)
            ?? false

        if let explicitStatus = try container.decodeIfPresent(String.self, forKey: .status), !explicitStatus.isEmpty {
            status = explicitStatus
        } else {
            let isActive = try container.decodeIfPresent(Bool.self, forKey: .active)
                ?? container.decodeIfPresent(Bool.self, forKey: .isActive)
                ?? false
            status = isActive ? "active" : "draft"
        }

        externalURL = try container.decodeIfPresent(String.self, forKey: .externalURL)
            ?? container.decodeIfPresent(String.self, forKey: .legacyExternalURL)
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        // Lenient: a malformed stored value must not fail the whole list.
        preorder = (try? container.decodeIfPresent(ProductPreorder.self, forKey: .preorder)) ?? nil

        let epoch = Date(timeIntervalSince1970: 0)
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        createdAt = decodedCreatedAt ?? decodedUpdatedAt ?? epoch
        updatedAt = decodedUpdatedAt ?? decodedCreatedAt ?? epoch
    }
}

private struct FlexibleInt: Decodable, Sendable {
    let value: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int.self) {
            value = intValue
            return
        }
        if let doubleValue = try? container.decode(Double.self) {
            value = Int(doubleValue)
            return
        }
        if let stringValue = try? container.decode(String.self),
           let intValue = Int(stringValue) {
            value = intValue
            return
        }

        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected integer-compatible value")
    }
}

private struct BackendProductImageMutation: Encodable, Sendable {
    let url: String
    let color: String?
    let isVideo: Bool
    let sortOrder: Int
}

private struct BackendProductMutation: Encodable, Sendable {
    let name: String
    let description: String
    let price: Int
    let salePrice: Int?
    let images: [BackendProductImageMutation]
    let videoURL: String?
    let colors: [String]
    let sizes: [String]
    let stock: [String: Int]
    let expectedStock: [String: Int]?
    let categoryId: String?
    let featured: Bool
    let isNewArrival: Bool
    let status: String
    let externalURL: String?
    let sortOrder: Int
    let preorder: ProductPreorder?

    private enum CodingKeys: String, CodingKey {
        case name
        case description
        case price
        case salePrice
        case images
        case videoURL = "videoUrl"
        case colors
        case sizes
        case stock
        case expectedStock
        case categoryId
        case featured
        case isNewArrival
        case status
        case externalURL = "externalUrl"
        case sortOrder
        case preorder
    }

    // salePrice, videoUrl, categoryId, externalUrl and preorder are Zod
    // `.nullable()` on the backend: an empty admin field must save as
    // explicit JSON null (synthesized encoding would omit the key, and
    // absent means "keep the stored value", so a cleared field could never
    // be persisted).
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(description, forKey: .description)
        try container.encode(price, forKey: .price)
        if let salePrice {
            try container.encode(salePrice, forKey: .salePrice)
        } else {
            try container.encodeNil(forKey: .salePrice)
        }
        try container.encode(images, forKey: .images)
        if let videoURL {
            try container.encode(videoURL, forKey: .videoURL)
        } else {
            try container.encodeNil(forKey: .videoURL)
        }
        try container.encode(colors, forKey: .colors)
        try container.encode(sizes, forKey: .sizes)
        try container.encode(stock, forKey: .stock)
        try container.encodeIfPresent(expectedStock, forKey: .expectedStock)
        if let categoryId {
            try container.encode(categoryId, forKey: .categoryId)
        } else {
            try container.encodeNil(forKey: .categoryId)
        }
        try container.encode(featured, forKey: .featured)
        try container.encode(isNewArrival, forKey: .isNewArrival)
        try container.encode(status, forKey: .status)
        if let externalURL {
            try container.encode(externalURL, forKey: .externalURL)
        } else {
            try container.encodeNil(forKey: .externalURL)
        }
        try container.encode(sortOrder, forKey: .sortOrder)
        if let preorder {
            try container.encode(preorder, forKey: .preorder)
        } else {
            try container.encodeNil(forKey: .preorder)
        }
    }
}

private struct BackendCategoryDTO: Decodable, Sendable {
    let id: String
    let name: String
    let icon: String?
    let imageURL: String?
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case icon
        case imageURL = "imageUrl"
        case sortOrder
        case createdAt
        case updatedAt
    }
}

private struct BackendCategoryMutation: Encodable, Sendable {
    let name: String
    let icon: String?
    let imageURL: String?
    let sortOrder: Int
    /// PUT-with-id only: true makes the backend 409 instead of overwriting
    /// an existing category with the same id.
    var createOnly: Bool? = nil

    private enum CodingKeys: String, CodingKey {
        case name
        case icon
        case imageURL = "imageUrl"
        case sortOrder
        case createOnly
    }

    // A cleared icon saves as explicit JSON null (absent means "keep").
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        if let icon {
            try container.encode(icon, forKey: .icon)
        } else {
            try container.encodeNil(forKey: .icon)
        }
        try container.encodeIfPresent(imageURL, forKey: .imageURL)
        try container.encode(sortOrder, forKey: .sortOrder)
        try container.encodeIfPresent(createOnly, forKey: .createOnly)
    }
}

private struct BackendCampaignDTO: Decodable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let imageURL: String
    let videoURL: String?
    let ctaText: String?
    let linkType: String
    let linkId: String?
    let externalURL: String?
    let isActive: Bool
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case subtitle
        case imageURL = "imageUrl"
        case videoURL = "videoUrl"
        case ctaText
        case linkType
        case linkId
        case externalURL = "externalUrl"
        case isActive
        case sortOrder
        case createdAt
        case updatedAt
    }
}

private struct BackendCampaignMutation: Encodable, Sendable {
    let title: String
    let subtitle: String?
    let imageURL: String
    let videoURL: String?
    let ctaText: String?
    let linkType: String
    let linkId: String?
    let externalURL: String?
    let isActive: Bool
    let sortOrder: Int

    private enum CodingKeys: String, CodingKey {
        case title
        case subtitle
        case imageURL = "imageUrl"
        case videoURL = "videoUrl"
        case ctaText
        case linkType
        case linkId
        case externalURL = "externalUrl"
        case isActive
        case sortOrder
    }
}

private struct BackendHomeSettingsDTO: Decodable, Sendable {
    let featuredHeader: String
    let featuredProductIds: [String]
    let featuredLinkMode: String
    let featuredHeroCampaignId: String?
    let featuredCustomCategoryId: String?
    let showFeaturedSection: Bool?
    let showNewArrivalsSection: Bool?
    let showSaleSection: Bool?
    let showRecentlyViewedSection: Bool?
    let homeSections: [HomeSectionSettings]?
}

private struct BackendHomeSettingsMutation: Encodable, Sendable {
    let featuredHeader: String
    let featuredProductIds: [String]
    let featuredLinkMode: String
    let featuredHeroCampaignId: String?
    let featuredCustomCategoryId: String?
    let showFeaturedSection: Bool
    let showNewArrivalsSection: Bool
    let showSaleSection: Bool
    let showRecentlyViewedSection: Bool
    let homeSections: [HomeSectionSettings]
}

private struct BackendOrderAddressDTO: Decodable, Sendable {
    let id: String
    let city: String
    let district: String
    let districtId: Int?
    let khoroo: String
    let horooId: Int?
    let building: String
    let apartment: String
    let phone: String?
    let notes: String?
    let isDefault: Bool
    let formatted: String?

    var formattedAddress: String {
        [city, district, khoroo, building, apartment]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

private struct BackendOrderItemDTO: Decodable, Sendable {
    let productId: String
    let productName: String
    let productImageURL: String?
    let lineCode: String?
    let size: String
    let color: String?
    let unitPrice: Int
    let quantity: Int
    // v2.3: snapshot taken at purchase time; missing on old orders = false.
    let preorder: Bool?

    private enum CodingKeys: String, CodingKey {
        case productId
        case productName
        case productImageURL = "productImageUrl"
        case lineCode
        case size
        case color
        case unitPrice
        case quantity
        case preorder
    }
}

private struct BackendDeliveryHandoffLineItemDTO: Decodable, Sendable {
    let lineCode: String
    let productId: String
    let productName: String
    let size: String
    let quantity: Int
}

private struct BackendDeliveryHandoffDTO: Decodable, Sendable {
    let handoffCode: String
    let status: String
    let packedBy: String?
    let packedAt: Date?
    let verifiedAt: Date?
    let lineItems: [BackendDeliveryHandoffLineItemDTO]
    let updatedAt: Date
}

private struct BackendDeliveryJobDTO: Decodable, Sendable {
    let provider: String
    let status: String
    let externalId: String?
    let attempts: Int
    let lastError: String?
    let nextRetryAt: Date?
    let handoff: BackendDeliveryHandoffDTO?
    let updatedAt: Date
}

private struct BackendRefundRequestDTO: Decodable, Sendable {
    let orderId: String
    let requestedBy: String
    let reason: String
    let notes: String?
    let amount: Int?
    let externalReference: String?
    let status: String
    let createdAt: Date
    let confirmedAt: Date?
}

private struct BackendOrderDTO: Decodable, Sendable {
    let id: String
    let userId: String
    let phone: String
    let items: [BackendOrderItemDTO]
    let deliveryOption: String
    let deliveryAddress: BackendOrderAddressDTO?
    let notes: String?
    let subtotal: Int
    let deliveryFee: Int
    let total: Int
    let status: String
    let paymentStatus: String
    let paymentMethod: String
    let refundRequest: BackendRefundRequestDTO?
    let deliveryJob: BackendDeliveryJobDTO?
    let createdAt: Date
    let updatedAt: Date
}

private struct BackendOrderStatusMutation: Encodable, Sendable {
    let status: String
    let paymentStatus: String?
}

private struct BackendRefundRequestMutation: Encodable, Sendable {
    let reason: String
    let notes: String?
    let amount: Int
    let externalReference: String?
}

private struct BackendUserProfileDTO: Decodable, Sendable {
    let id: String
    let phone: String?
    let fullName: String?
    let email: String?
    let avatarURL: String?
    let role: String
    let canRecordSales: Bool?
    let createdAt: Date
    let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case phone
        case fullName
        case email
        case avatarURL = "avatarUrl"
        case role
        case canRecordSales
        case createdAt
        case updatedAt
    }
}

private struct BackendUserRoleMutation: Encodable, Sendable {
    let role: String
}

private struct BackendAllowlistEntryDTO: Decodable, Sendable {
    let phone: String
    let role: String
    let addedByUid: String?
    let addedByPhone: String?
    let addedAt: Date
    let updatedAt: Date
}

private struct BackendAllowlistMutation: Encodable, Sendable {
    let phone: String
    let role: String
}

private struct BackendReviewDTO: Decodable, Sendable {
    let id: String
    let productId: String
    let userId: String
    let userName: String
    let rating: Int
    let title: String?
    let comment: String?
    let status: String
    let isVerifiedPurchase: Bool
    let createdAt: Date
    let updatedAt: Date
}

private struct BackendReviewModerationMutation: Encodable, Sendable {
    let status: String
}

private struct BackendFeedbackItemDTO: Decodable, Sendable {
    let id: String
    let userId: String
    let type: String
    let message: String
    let npsRating: Int?
    let appVersion: String?
    let deviceInfo: String?
    let createdAt: Date
}

private struct BackendFeedbackSummaryDTO: Decodable, Sendable {
    let total: Int
    let bugs: Int
    let featureRequests: Int
    let general: Int
    let npsResponses: Int
    let npsScore: Int

    private enum CodingKeys: String, CodingKey {
        case total
        case bugs
        case featureRequests
        case general
        case npsResponses
        case npsScore
    }
}

private struct BackendFeedbackListResponse: Decodable, Sendable {
    let items: [BackendFeedbackItemDTO]
    let summary: BackendFeedbackSummaryDTO
}

private enum BackendJSONValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: BackendJSONValue])
    case array([BackendJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode([String: BackendJSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([BackendJSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON payload value")
        }
    }

    var displayValue: String {
        switch self {
        case let .string(value):
            return value
        case let .number(value):
            return value.rounded() == value ? String(Int(value)) : String(value)
        case let .bool(value):
            return value ? "true" : "false"
        case let .object(value):
            return value
                .sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value.displayValue)" }
                .joined(separator: ", ")
        case let .array(value):
            return value.map(\.displayValue).joined(separator: ", ")
        case .null:
            return "null"
        }
    }
}

private struct BackendAuditLogDTO: Decodable, Sendable {
    let id: String
    let actorUid: String
    let actorRole: String
    let action: String
    let targetType: String
    let targetId: String
    let payload: [String: String]
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case actorUid
        case actorRole
        case action
        case targetType
        case targetId
        case payload
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        actorUid = try container.decode(String.self, forKey: .actorUid)
        actorRole = try container.decode(String.self, forKey: .actorRole)
        action = try container.decode(String.self, forKey: .action)
        targetType = try container.decode(String.self, forKey: .targetType)
        targetId = try container.decode(String.self, forKey: .targetId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        let rawPayload = try container.decodeIfPresent([String: BackendJSONValue].self, forKey: .payload) ?? [:]
        payload = rawPayload.mapValues(\.displayValue)
    }
}

private struct BackendMobileAppConfigDTO: Decodable, Sendable {
    let minimumAppVersion: String
    let latestAppVersion: String
    let forceUpdate: Bool
    let algoliaAppId: String
    let algoliaSearchApiKey: String
    let createdAt: Date
    let updatedAt: Date
}

private struct BackendMobileAppConfigMutation: Encodable, Sendable {
    let minimumAppVersion: String
    let latestAppVersion: String
    let forceUpdate: Bool
    let algoliaAppId: String
    let algoliaSearchApiKey: String
}

private struct BackendAdminNotificationRecordDTO: Decodable, Sendable {
    let id: String
    let userId: String
    let type: String
    let title: String
    let body: String
    let createdAt: Date
}

private struct BackendAdminNotificationRequest: Encodable, Sendable {
    let userId: String?
    let audience: String
    let type: String
    let title: String
    let body: String
    let payload: [String: String]
}

private struct BackendAdminNotificationResponse: Decodable, Sendable {
    let notification: BackendAdminNotificationRecordDTO
    let successCount: Int
    let failureCount: Int
    let skippedByPreference: Bool?
    let recipientCount: Int?
    let skippedByPreferenceCount: Int?
}

private struct BackendOrderStatusCountsDTO: Decodable, Sendable {
    let pending: Int
    let confirmed: Int
    let processing: Int
    let shipped: Int
    let delivered: Int
    let cancelled: Int

    var asDictionary: [String: Int] {
        [
            OrderStatus.pending.rawValue: pending,
            OrderStatus.confirmed.rawValue: confirmed,
            OrderStatus.processing.rawValue: processing,
            OrderStatus.shipped.rawValue: shipped,
            OrderStatus.delivered.rawValue: delivered,
            OrderStatus.cancelled.rawValue: cancelled,
        ]
    }
}

private struct BackendPaymentStatusCountsDTO: Decodable, Sendable {
    let pending: Int
    let awaitingPayment: Int
    let paid: Int
    let expired: Int
    let failed: Int
    let refunded: Int

    private enum CodingKeys: String, CodingKey {
        case pending
        case awaitingPayment = "awaiting_payment"
        case paid
        case expired
        case failed
        case refunded
    }

    var asDictionary: [String: Int] {
        [
            PaymentStatus.pending.rawValue: pending,
            PaymentStatus.awaitingPayment.rawValue: awaitingPayment,
            PaymentStatus.paid.rawValue: paid,
            PaymentStatus.expired.rawValue: expired,
            PaymentStatus.failed.rawValue: failed,
            PaymentStatus.refunded.rawValue: refunded,
        ]
    }
}

private struct BackendDeliveryStatusCountsDTO: Decodable, Sendable {
    let pending: Int
    let queued: Int
    let sent: Int
    let delivered: Int
    let failedRetryable: Int
    let failedTerminal: Int
    let cancelled: Int

    private enum CodingKeys: String, CodingKey {
        case pending
        case queued
        case sent
        case delivered
        case failedRetryable = "failed_retryable"
        case failedTerminal = "failed_terminal"
        case cancelled
    }

    var asDictionary: [String: Int] {
        [
            "pending": pending,
            "queued": queued,
            "sent": sent,
            "delivered": delivered,
            "failed_retryable": failedRetryable,
            "failed_terminal": failedTerminal,
            "cancelled": cancelled,
        ]
    }
}

private struct BackendRevenueSummaryDTO: Decodable, Sendable {
    let gross: Int
    let paid: Int
    let refunded: Int
}

private struct BackendReviewStatusCountsDTO: Decodable, Sendable {
    let pending: Int
    let approved: Int
    let rejected: Int
}

private struct BackendProductSalesInsightDTO: Decodable, Sendable {
    let productId: String
    let name: String
    let imageUrl: String?
    let quantitySold: Int
    let revenue: Int
}

private struct BackendProductStockInsightDTO: Decodable, Sendable {
    let productId: String
    let name: String
    let imageUrl: String?
    let totalStock: Int
    let outOfStockSizes: [String]
}

private struct BackendProductRatingInsightDTO: Decodable, Sendable {
    let productId: String
    let name: String
    let averageRating: Double
    let reviewCount: Int
}

private struct BackendProductNameRefDTO: Decodable, Sendable {
    let productId: String
    let name: String
}

private struct BackendProductInsightsDTO: Decodable, Sendable {
    let windowDays: Int
    let paidOrders: Int
    let unitsSold: Int
    let revenue: Int
    let topProducts: [BackendProductSalesInsightDTO]
    let outOfStock: [BackendProductStockInsightDTO]
    let lowStock: [BackendProductStockInsightDTO]
    let staleProductCount: Int
    let staleProducts: [BackendProductNameRefDTO]
    let bestRated: [BackendProductRatingInsightDTO]
    let worstRated: [BackendProductRatingInsightDTO]
}

private struct BackendStoreTrendDTO: Decodable, Sendable {
    let windowDays: Int
    let currentRevenue: Int
    let previousRevenue: Int
    let currentOrders: Int
    let previousOrders: Int
    let currentAverageOrderValue: Int
    let previousAverageOrderValue: Int
}

private struct BackendExchangeRateDTO: Decodable, Sendable {
    let currency: String
    let midRate: Double
    let buyRate: Double?
    let sellRate: Double?
}

private struct BackendMacroIndicatorDTO: Decodable, Sendable {
    let code: String
    let year: Int
    let value: Double
    let previousYear: Int?
    let previousValue: Double?
}

private struct BackendMarketInsightsDTO: Decodable, Sendable {
    let storeTrend: BackendStoreTrendDTO
    let exchangeRates: [BackendExchangeRateDTO]
    let ratesFetchedAt: String?
    let ratesSource: String?
    let macro: [BackendMacroIndicatorDTO]
    let macroSource: String?
}

private struct BackendAdminDashboardDTO: Decodable, Sendable {
    let activeProducts: Int
    let draftProducts: Int
    let archivedProducts: Int
    let ordersByStatus: BackendOrderStatusCountsDTO
    let paymentsByStatus: BackendPaymentStatusCountsDTO
    let deliveriesByStatus: BackendDeliveryStatusCountsDTO
    let revenue: BackendRevenueSummaryDTO
    let reviews: BackendReviewStatusCountsDTO
    let feedback: BackendFeedbackSummaryDTO
    // Optional so the app keeps working against a backend that has not
    // shipped these insight fields yet.
    let productInsights: BackendProductInsightsDTO?
    let marketInsights: BackendMarketInsightsDTO?
}

private struct BackendSearchReindexResponse: Decodable, Sendable {
    let indexed: Int
}

private struct BackendDuplicateProductCandidateDTO: Decodable, Sendable {
    let id: String
    let name: String
    let createdAt: Date
    let primaryImageURL: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case createdAt
        case primaryImageURL = "primaryImageUrl"
    }
}

private struct BackendDuplicateProductGroupDTO: Decodable, Sendable {
    let key: String
    let products: [BackendDuplicateProductCandidateDTO]
}

private struct BackendDuplicateProductReportDTO: Decodable, Sendable {
    let totalProducts: Int
    let duplicateGroups: [BackendDuplicateProductGroupDTO]
    let generatedAt: Date
}

private struct BackendDeleteDuplicateProductsRequest: Encodable, Sendable {
    let productIds: [String]
    let deleteStorageObjects: Bool
}

private struct BackendDeleteDuplicateProductsResponse: Decodable, Sendable {
    let deleted: Int
    let storageObjectsDeleted: Int
}

private struct BackendDeliveryMetadataSyncResponse: Decodable, Sendable {
    let duuregCount: Int
    let horooCount: Int
}

private struct BackendPaymentReconciliationResponse: Decodable, Sendable {
    let checked: Int
    let finalized: Int
}

// MARK: - Mapping helpers

private extension NotificationType {
    var backendNotificationTypeValue: String {
        switch self {
        case .general:
            return NotificationType.system.rawValue
        default:
            return rawValue
        }
    }
}

private extension CampaignLinkType {
    func toBackendValue() -> String {
        switch self {
        case .category:
            return "category"
        case .collection:
            return "collection"
        case .product:
            return "product"
        case .external:
            return "url"
        case .none:
            return "none"
        }
    }
}

private extension String {
    func toCampaignLinkType() -> CampaignLinkType {
        switch lowercased() {
        case "category":
            return .category
        case "collection":
            return .collection
        case "product":
            return .product
        case "url":
            return .external
        default:
            return .none
        }
    }

    func toFeaturedLinkMode() -> FeaturedLinkMode {
        switch lowercased() {
        case "custom_category", "custom_products":
            return .custom
        default:
            return .sameAsHero
        }
    }

    func toOrderStatus() -> OrderStatus {
        OrderStatus(rawValue: lowercased()) ?? .pending
    }

    func toPaymentStatus() -> PaymentStatus {
        PaymentStatus(rawValue: lowercased()) ?? .pending
    }

    func toUserRole() -> UserRole {
        UserRole(rawValue: lowercased()) ?? .customer
    }
}

private extension FeaturedLinkMode {
    func toBackendValue(featuredProductIds: [String], featuredCustomCategoryId: String) -> String {
        switch self {
        case .sameAsHero:
            return FeaturedLinkMode.sameAsHero.rawValue
        case .custom:
            if !featuredProductIds.isEmpty {
                return "custom_products"
            }
            if featuredCustomCategoryId != Category.allId {
                return "custom_category"
            }
            return "custom_category"
        }
    }
}
