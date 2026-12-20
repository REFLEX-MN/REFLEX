import Foundation

@Observable
public final class ProductService {
    public static let shared = ProductService()
    private static let catalogListLimit = "500"

    public var products: [Product] = []
    public var categories: [Category] = []
    public var campaigns: [Campaign] = []
    public var homeSettings: HomeSettings = .default

    /// Curated subsets returned by `/v1/catalog/home`. We keep them separate
    /// from `products` so HomeView can render in one request without paying
    /// for the full ~500 KB catalog payload.
    public var featuredProducts: [Product] = []
    public var newArrivals: [Product] = []
    public var saleProducts: [Product] = []
    public var homeSections: [HomeProductSection] = []

    /// v2.1 home content: single campaign cover and event takeover. Nil when
    /// the backend (or an older cached payload) doesn't send them.
    public var homeCampaign: HomeCampaign?
    public var homeTakeover: HomeTakeover?
    /// v2.3 live announcement. The backend only serves it while the stream
    /// switch is on; nil = show nothing.
    public var homeLive: HomeLive?

    public var isLoading = false
    public var error: Error?
    public var productsError: Error?

    /// Set to true when we have at least loaded the cached-from-disk payload.
    /// Lets HomeView skip its loading shimmer and render immediately even
    /// before the network fetch completes.
    public var hasHydratedHome = false
    public var hasHydratedProducts = false

    private let apiClient: APIClientProtocol
    private let homeCacheURL: URL?
    private let productsCacheURL: URL?
    // Home shows the saved copy at once, however old, while launch's
    // prewarmHome() fetches fresh data. Waiting on the network instead cost
    // 1-4 s per open on Mongolian mobile links.
    private let homeCacheTTL: TimeInterval = 7 * 24 * 60 * 60
    // The takeover and the live row are time-sensitive: from an older saved
    // copy they wait for the network instead of flashing a stale ad.
    nonisolated private static let homeTimeSensitiveTTL: TimeInterval = 5 * 60
    private let productsCacheTTL: TimeInterval = 5 * 60
    // Matches Android's catalog reuse window so both clients agree on freshness.
    private let categoriesCacheTTL: TimeInterval = 5 * 60

    /// In-flight home fetch task. Used to coalesce concurrent callers so
    /// `prewarmHome()` racing with `HomeView.task` (or rapid app
    /// background→foreground transitions) only triggers one network request
    /// and one set of @Observable mutations.
    private var inFlightHomeFetch: Task<Void, Never>?

    /// Timestamp of the last successful network fetch. Used by
    /// `refreshHomeIfStale()` so we don't hammer the backend every time
    /// the user toggles between apps.
    /// When the last network home fetch landed. Public so HomeView can
    /// re-read the service after a refresh replaces the saved copy it showed.
    public private(set) var lastHomeFetchAt: Date?
    private var lastProductsFetchAt: Date?
    private var lastCategoriesFetchAt: Date?

    /// Coalesces concurrent product-list callers (shop tab, favorites, etc.).
    private var inFlightProductsFetch: Task<Void, Never>?
    private var inFlightCategoriesFetch: Task<Void, Never>?
    @ObservationIgnored private(set) var cacheHydrationTask: Task<Void, Never>?

    public convenience init(apiClient: APIClientProtocol = APIClient.shared) {
        self.init(apiClient: apiClient, cacheDirectory: Self.makeCacheDirectoryURL())
    }

    init(
        apiClient: APIClientProtocol,
        cacheDirectory: URL?,
        readCacheData: @escaping @Sendable (URL) -> Data? = { try? Data(contentsOf: $0) }
    ) {
        self.apiClient = apiClient
        self.homeCacheURL = cacheDirectory?.appendingPathComponent("reflex-catalog-home.v1.json")
        self.productsCacheURL = cacheDirectory?.appendingPathComponent("reflex-catalog-products.v2.json")
        let homeURL = self.homeCacheURL
        let homeTTL = self.homeCacheTTL
        let productsURL = self.productsCacheURL
        let productsTTL = self.productsCacheTTL
        cacheHydrationTask = Task.detached(priority: .utility) { [weak self, homeURL, homeTTL, productsURL, productsTTL] in
            if let homeEnvelope = Self.loadCachedHomeEnvelope(url: homeURL, ttl: homeTTL, readData: readCacheData) {
                await MainActor.run { [weak self] in
                    self?.applyCachedHome(envelope: homeEnvelope)
                }
            }
            if let productsEnvelope = Self.loadCachedProductsEnvelope(url: productsURL, ttl: productsTTL, readData: readCacheData) {
                await MainActor.run { [weak self] in
                    self?.applyCachedProducts(envelope: productsEnvelope)
                }
            }
        }
    }

    /// One-shot fetch for the home screen. Replaces the old fetchCampaigns +
    /// fetchHomeSettings + fetchProducts trio so HomeView only blocks on a
    /// single request (the small ~50 KB home payload) instead of also waiting
    /// for the full product list.
    ///
    /// Concurrent callers share a single underlying request — both
    /// `prewarmHome()` (fired during the splash) and `HomeView.task` race
    /// in practice, and we don't want the @Observable state to be mutated
    /// twice in quick succession.
    @MainActor
    public func fetchHome() async {
        if let existing = inFlightHomeFetch {
            await existing.value
            return
        }

        let task = Task<Void, Never> { @MainActor in
            await self.performHomeFetch()
        }
        inFlightHomeFetch = task
        await task.value
        // We're on the main actor for this whole function, so no parallel
        // caller can have replaced `inFlightHomeFetch` while we awaited.
        inFlightHomeFetch = nil
    }

    @MainActor
    private func performHomeFetch() async {
        do {
            let response = try await fetchHomePayload()
            // We are back on the main actor here (function is @MainActor),
            // so all @Observable writes are serialized with SwiftUI reads.
            campaigns = response.campaigns.map { $0.toCampaign() }
            featuredProducts = response.featuredProducts.map { $0.toProduct() }
            newArrivals = response.newArrivals.map { $0.toProduct() }
            saleProducts = (response.saleProducts ?? []).map { $0.toProduct() }
            homeSections = (response.homeSections ?? []).map { $0.toHomeProductSection() }
            homeCampaign = response.campaign?.toHomeCampaign()
            homeTakeover = response.takeover?.toHomeTakeover()
            homeLive = response.live?.toHomeLive()
            homeSettings = response.homeSettings
            hasHydratedHome = true
            lastHomeFetchAt = Date()
            prefetchHomeImages()
            // A degraded home payload can arrive with no categories; keep the
            // ones we already have rather than blanking the shop rail.
            let homeCategories = response.categories.map { $0.toCategory() }
            if !homeCategories.isEmpty {
                categories = homeCategories
                lastCategoriesFetchAt = lastHomeFetchAt
            }
            error = nil
            // Disk write is fine off-main; do it in a detached task so we
            // don't block the UI thread on file I/O.
            let envelope = response
            Task.detached(priority: .utility) { [weak self] in
                self?.persistHomeToDisk(envelope)
            }
        } catch {
            self.error = error
        }
    }

    /// Kick off a non-blocking refresh of the home payload. Called from
    /// REFLEXApp during launch so the network request runs in parallel with
    /// the splash screen and Firebase setup, instead of starting only after
    /// HomeView appears.
    public func prewarmHome() {
        Task { @MainActor [weak self] in
            await self?.fetchHome()
        }
    }

    /// Suspends until the one-time disk-cache hydration attempt finishes.
    /// REFLEXApp uses this to run Firebase setup only after any cached Home
    /// content has been published (fast: bounded by one disk read; returns
    /// immediately on a fresh install).
    public func awaitCacheHydration() async {
        await cacheHydrationTask?.value
    }

    /// Called when the app returns to the foreground. If our last successful
    /// fetch is older than `staleAfter` seconds, kick off a refresh in the
    /// background so the home screen has fresh data without the user having
    /// to pull-to-refresh.
    public func refreshHomeIfStale(staleAfter seconds: TimeInterval = 60) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let last = self.lastHomeFetchAt,
               Date().timeIntervalSince(last) < seconds {
                return
            }
            await self.fetchHome()
        }
    }

    // MARK: - Disk cache

    private static func makeCacheDirectoryURL() -> URL? {
        try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }

    nonisolated private static func loadCachedHomeEnvelope(url: URL?, ttl: TimeInterval, readData: (URL) -> Data?) -> CachedHomeEnvelope? {
        guard let url,
              let data = readData(url),
              let envelope = try? JSONDecoder.backendDecoder.decode(CachedHomeEnvelope.self, from: data),
              Date().timeIntervalSince(envelope.savedAt) < ttl
        else { return nil }

        return envelope
    }

    @MainActor
    private func applyCachedHome(envelope: CachedHomeEnvelope) {
        // Don't clobber data we already have in memory (e.g. a network fetch
        // that finished before this background-loaded disk read).
        guard !hasHydratedHome else { return }

        campaigns = envelope.payload.campaigns.map { $0.toCampaign() }
        featuredProducts = envelope.payload.featuredProducts.map { $0.toProduct() }
        newArrivals = envelope.payload.newArrivals.map { $0.toProduct() }
        saleProducts = (envelope.payload.saleProducts ?? []).map { $0.toProduct() }
        homeSections = (envelope.payload.homeSections ?? []).map { $0.toHomeProductSection() }
        homeCampaign = envelope.payload.campaign?.toHomeCampaign()
        let isRecent = Date().timeIntervalSince(envelope.savedAt) < Self.homeTimeSensitiveTTL
        homeTakeover = isRecent ? envelope.payload.takeover?.toHomeTakeover() : nil
        homeLive = isRecent ? envelope.payload.live?.toHomeLive() : nil
        let cachedCategories = envelope.payload.categories.map { $0.toCategory() }
        if lastCategoriesFetchAt == nil, !cachedCategories.isEmpty {
            categories = cachedCategories
            lastCategoriesFetchAt = envelope.savedAt
        }
        homeSettings = envelope.payload.homeSettings
        hasHydratedHome = true
        prefetchHomeImages()
    }

    /// Warms the image cache with every photo the home screen can show: the
    /// cover/takeover at full size and the first photo of each rail product.
    @MainActor
    private func prefetchHomeImages() {
        let railProducts = featuredProducts + newArrivals + saleProducts + homeSections.flatMap(\.products)
        var seen = Set<String>()
        let thumbnails = railProducts
            .compactMap { $0.primaryImage.map { $0.thumbnailURL ?? $0.url } }
            .filter { seen.insert($0).inserted }
        let covers = [homeCampaign?.imageURL, homeTakeover?.imageURL].compactMap { $0 }
        Task.detached(priority: .utility) {
            CachedImage.prefetch(thumbnails: Array(thumbnails.prefix(60)), highResolution: covers)
        }
    }

    nonisolated private func persistHomeToDisk(_ payload: BackendCatalogHomeDTO) {
        guard let url = homeCacheURL else { return }
        let envelope = CachedHomeEnvelope(savedAt: Date(), payload: payload)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(envelope) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    nonisolated private static func loadCachedProductsEnvelope(url: URL?, ttl: TimeInterval, readData: (URL) -> Data?) -> CachedProductsEnvelope? {
        guard let url,
              let data = readData(url),
              let envelope = try? JSONDecoder.backendDecoder.decode(CachedProductsEnvelope.self, from: data),
              Date().timeIntervalSince(envelope.savedAt) < ttl
        else { return nil }

        return envelope
    }

    @MainActor
    private func applyCachedProducts(envelope: CachedProductsEnvelope) {
        guard !hasHydratedProducts else { return }

        products = envelope.payload.map { $0.toProduct() }
        hasHydratedProducts = true
        lastProductsFetchAt = envelope.savedAt
    }

    nonisolated private func persistProductsToDisk(_ payload: [BackendCatalogProductDTO]) {
        guard let url = productsCacheURL else { return }
        let envelope = CachedProductsEnvelope(savedAt: Date(), payload: payload)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(envelope) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    @MainActor
    public func fetchProducts(force: Bool = false) async {
        if let existing = inFlightProductsFetch {
            await existing.value
            return
        }

        if !force,
           let last = lastProductsFetchAt,
           Date().timeIntervalSince(last) < productsCacheTTL,
           hasHydratedProducts {
            return
        }

        let task = Task<Void, Never> { @MainActor in
            self.isLoading = true
            defer {
                self.isLoading = false
                self.inFlightProductsFetch = nil
            }

            do {
                let response: [BackendCatalogProductDTO] = try await self.apiClient.request(
                    "/v1/catalog/products",
                    method: .get,
                    body: nil,
                    requiresAuth: false,
                    requiresAppCheck: false,
                    idempotencyKey: nil,
                    queryItems: [URLQueryItem(name: "limit", value: Self.catalogListLimit)]
                )
                self.products = response.map { $0.toProduct() }
                self.hasHydratedProducts = true
                self.lastProductsFetchAt = Date()
                self.error = nil
                self.productsError = nil
                Task.detached(priority: .utility) { [weak self] in
                    self?.persistProductsToDisk(response)
                }
            } catch {
                self.error = error
                self.productsError = error
                if self.products.isEmpty {
                    self.products = []
                }
            }
        }

        inFlightProductsFetch = task
        await task.value
    }

    public func fetchFeaturedProducts() async -> [Product] {
        do {
            let response = try await fetchHomePayload()
            homeSettings = response.homeSettings
            return response.featuredProducts.map { $0.toProduct() }
        } catch {
            self.error = error
            return []
        }
    }

    public func fetchNewArrivals() async -> [Product] {
        do {
            let response = try await fetchHomePayload()
            return response.newArrivals.map { $0.toProduct() }
        } catch {
            self.error = error
            return []
        }
    }

    @MainActor
    public func fetchCategories(force: Bool = false) async {
        if let existing = inFlightCategoriesFetch {
            await existing.value
            return
        }

        if !force,
           let last = lastCategoriesFetchAt,
           Date().timeIntervalSince(last) < categoriesCacheTTL {
            return
        }

        let task = Task<Void, Never> { @MainActor in
            defer { self.inFlightCategoriesFetch = nil }
            do {
                let response: [BackendCatalogCategoryDTO] = try await self.apiClient.request(
                    "/v1/catalog/categories",
                    method: .get,
                    body: nil,
                    requiresAuth: false,
                    requiresAppCheck: false,
                    idempotencyKey: nil,
                    queryItems: nil
                )
                self.categories = response.map { $0.toCategory() }
                self.lastCategoriesFetchAt = Date()
                self.error = nil
            } catch {
                self.error = error
                // Keep whatever categories we already have — a transient
                // failure shouldn't blank the category rail. Clearing the
                // timestamp makes the next call retry instead of waiting
                // out the TTL.
                self.lastCategoriesFetchAt = nil
            }
        }
        inFlightCategoriesFetch = task
        await task.value
    }

    public func fetchCampaigns() async {
        do {
            let response: [BackendCatalogCampaignDTO] = try await apiClient.request(
                "/v1/catalog/campaigns",
                method: .get,
                body: nil,
                requiresAuth: false,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            campaigns = response.map { $0.toCampaign() }
            error = nil
        } catch {
            self.error = error
            campaigns = []
        }
    }

    public func fetchHomeSettings() async {
        do {
            let response = try await fetchHomePayload()
            homeSettings = response.homeSettings
            error = nil
        } catch {
            self.error = error
            homeSettings = .default
        }
    }

    public func fetchProducts(byCategory categoryId: String) async -> [Product] {
        do {
            let response: [BackendCatalogProductDTO] = try await apiClient.request(
                "/v1/catalog/products",
                method: .get,
                body: nil,
                requiresAuth: false,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: [
                    URLQueryItem(name: "categoryId", value: categoryId),
                    URLQueryItem(name: "limit", value: Self.catalogListLimit)
                ]
            )
            error = nil
            return response.map { $0.toProduct() }
        } catch {
            self.error = error
            return []
        }
    }

    public func searchProducts(query: String) async -> [Product] {
        guard !query.isEmpty else { return [] }

        do {
            return try await AlgoliaService.shared.search(query: query)
        } catch {
            do {
                let response: [BackendCatalogProductDTO] = try await apiClient.request(
                    "/v1/search",
                    method: .get,
                    body: nil,
                    requiresAuth: false,
                    requiresAppCheck: false,
                    idempotencyKey: nil,
                    queryItems: [URLQueryItem(name: "q", value: query)]
                )
                self.error = nil
                return response.map { $0.toProduct() }
            } catch {
                self.error = error
                return []
            }
        }
    }

    /// Content-based recommendations from GET /v1/catalog/products/{id}/similar
    /// (up to 8 catalog product DTOs). `productId` is the backend string id
    /// (`Product.sourceId`). Returns [] on failure so callers can just hide
    /// the rail.
    public func fetchSimilarProducts(productId: String) async -> [Product] {
        do {
            let response: [BackendCatalogProductDTO] = try await apiClient.request(
                "/v1/catalog/products/\(productId)/similar",
                method: .get,
                body: nil,
                requiresAuth: false,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            return response.map { $0.toProduct() }
        } catch {
            return []
        }
    }

    public func fetchProduct(id: String) async -> Product? {
        do {
            let response: BackendCatalogProductDTO = try await apiClient.request(
                "/v1/catalog/products/\(id)",
                method: .get,
                body: nil,
                requiresAuth: false,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            error = nil
            return response.toProduct()
        } catch {
            self.error = error
            return nil
        }
    }

    private func fetchHomePayload() async throws -> BackendCatalogHomeDTO {
        try await apiClient.request(
            "/v1/catalog/home",
            method: .get,
            body: nil,
            requiresAuth: false,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil
        )
    }
}

private struct CachedHomeEnvelope: Codable, Sendable {
    let savedAt: Date
    let payload: BackendCatalogHomeDTO
}

private struct CachedProductsEnvelope: Codable, Sendable {
    let savedAt: Date
    let payload: [BackendCatalogProductDTO]
}

private struct BackendCatalogProductImageDTO: Codable, Sendable {
    let url: String
    let thumbnailURL: String?
    let color: String?
    let isVideo: Bool
    let sortOrder: Int

    private enum CodingKeys: String, CodingKey {
        case url
        case thumbnailURL = "thumbnailUrl"
        case color
        case isVideo
        case sortOrder
    }
}

private struct BackendCatalogProductDTO: Codable, Sendable {
    let id: String
    let name: String
    let description: String
    let price: Int
    let salePrice: Int?
    let images: [BackendCatalogProductImageDTO]
    let videoURL: String?
    let colors: [String]?
    let sizes: [String]
    let stock: [String: Int]?
    let categoryId: String?
    let featured: Bool
    let isNewArrival: Bool
    let status: String
    let externalURL: String?
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date
    // Review aggregates (v2). Older documents omit them: read as nil / 0.
    let ratingAvg: Double?
    let ratingCount: Int?
    // v2.3 preorder window. Older payloads omit it: normal product.
    let preorder: ProductPreorder?
    // Shop stats and flash-sale end (coupons release). Older payloads omit them.
    let soldCount: Int?
    let saleEndsAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case price
        case salePrice
        case images
        case videoURL = "videoUrl"
        case colors
        case sizes
        case stock
        case categoryId
        case featured
        case isNewArrival
        case status
        case externalURL = "externalUrl"
        case sortOrder
        case createdAt
        case updatedAt
        case ratingAvg
        case ratingCount
        case preorder
        case soldCount
        case saleEndsAt
    }

    func toProduct() -> Product {
        Product(
            id: UUID(uuidString: id) ?? id.deterministicUUID,
            sourceId: id,
            name: name,
            description: description,
            price: Decimal(price),
            salePrice: salePrice.map { Decimal($0) },
            images: images
                .sorted { $0.sortOrder < $1.sortOrder }
                .map {
                    ProductImage(
                        url: $0.url,
                        thumbnailURL: $0.thumbnailURL,
                        color: $0.color,
                        isVideo: $0.isVideo,
                        sortOrder: $0.sortOrder
                    )
                },
            videoURL: videoURL,
            colors: colors ?? [],
            sizes: sizes.compactMap { ProductSize(rawValue: $0) },
            stock: stock ?? [:],
            isFeatured: featured,
            isNewArrival: isNewArrival,
            categoryId: categoryId,
            externalUrl: externalURL,
            ratingAvg: ratingAvg,
            ratingCount: ratingCount ?? 0,
            preorder: preorder,
            soldCount: soldCount ?? 0,
            saleEndsAt: saleEndsAt,
            updatedAt: updatedAt
        )
    }
}

private struct BackendCatalogCategoryDTO: Codable, Sendable {
    let id: String
    let name: String
    let icon: String?
    let imageURL: String?
    let sortOrder: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case icon
        case imageURL = "imageUrl"
        case sortOrder
    }

    func toCategory() -> Category {
        Category(
            id: id,
            name: name,
            icon: icon,
            imageURL: imageURL,
            sortOrder: sortOrder
        )
    }
}

private struct BackendCatalogCampaignDTO: Codable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let imageURL: String?
    let videoURL: String?
    let ctaText: String?
    let linkType: String
    let linkId: String?
    let externalURL: String?
    let isActive: Bool
    let sortOrder: Int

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
    }

    func toCampaign() -> Campaign {
        let resolvedImageURL = imageURL?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonEmptyString ?? CampaignImageFallbacks.url(forTitle: title, sortOrder: sortOrder)

        return Campaign(
            id: UUID(uuidString: id) ?? id.deterministicUUID,
            title: title,
            subtitle: subtitle,
            imageURL: resolvedImageURL,
            videoURL: videoURL,
            ctaText: ctaText ?? "ҮЗЭХ",
            linkType: linkType.catalogCampaignLinkType,
            linkId: linkId,
            externalURL: externalURL,
            isActive: isActive,
            sortOrder: sortOrder
        )
    }
}

private struct BackendCatalogHomeDTO: Codable, Sendable {
    let campaigns: [BackendCatalogCampaignDTO]
    let featuredProducts: [BackendCatalogProductDTO]
    let newArrivals: [BackendCatalogProductDTO]
    let saleProducts: [BackendCatalogProductDTO]?
    let homeSections: [BackendCatalogHomeSectionDTO]?
    let categories: [BackendCatalogCategoryDTO]
    let homeSettings: HomeSettings
    // v2.1 optional home content. Optionals only, so payloads and cached
    // envelopes from before these fields still decode.
    let campaign: BackendHomeCampaignDTO?
    let takeover: BackendHomeTakeoverDTO?
    // v2.3 live announcement; optional for the same reason.
    let live: BackendHomeLiveDTO?
}

/// "live" home field. The backend already filters inactive configs to null,
/// but we still gate on `active` and require a URL so stale caches or manual
/// writes can't surface a dead button.
private struct BackendHomeLiveDTO: Codable, Sendable {
    let active: Bool?
    let url: String?
    let title: String?

    func toHomeLive() -> HomeLive? {
        guard active ?? false, let url = url?.nonEmptyString else { return nil }
        return HomeLive(url: url, title: title?.nonEmptyString)
    }
}

/// "campaign" home field. Every property is optional on the wire; entries
/// without a title or image map to nil and the cover simply stays hidden.
private struct BackendHomeCampaignDTO: Codable, Sendable {
    let title: String?
    let kicker: String?
    let imageURL: String?
    let videoURL: String?
    let deepLink: String?

    private enum CodingKeys: String, CodingKey {
        case title
        case kicker
        case imageURL = "imageUrl"
        case videoURL = "videoUrl"
        case deepLink
    }

    func toHomeCampaign() -> HomeCampaign? {
        guard let title = title?.nonEmptyString, let imageURL = imageURL?.nonEmptyString else { return nil }
        return HomeCampaign(
            title: title,
            kicker: kicker?.nonEmptyString,
            imageURL: imageURL,
            videoURL: videoURL?.nonEmptyString,
            deepLink: deepLink?.nonEmptyString
        )
    }
}

/// "takeover" home field. `active` defaults to false. `endsAt` is decoded
/// leniently (raw string, fractional-then-plain ISO 8601 fallback): the field
/// is Zod `datetime({ offset: true })`, so one exotic-but-legal date must map
/// to nil instead of failing the whole home payload onto stale cache.
private struct BackendHomeTakeoverDTO: Codable, Sendable {
    let active: Bool?
    let title: String?
    let subtitle: String?
    let imageURL: String?
    let videoURL: String?
    let deepLink: String?
    let endsAt: Date?

    private enum CodingKeys: String, CodingKey {
        case active
        case title
        case subtitle
        case imageURL = "imageUrl"
        case videoURL = "videoUrl"
        case deepLink
        case endsAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        active = try container.decodeIfPresent(Bool.self, forKey: .active)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        imageURL = try container.decodeIfPresent(String.self, forKey: .imageURL)
        videoURL = try container.decodeIfPresent(String.self, forKey: .videoURL)
        deepLink = try container.decodeIfPresent(String.self, forKey: .deepLink)
        let rawEndsAt = (try? container.decodeIfPresent(String.self, forKey: .endsAt)) ?? nil
        endsAt = rawEndsAt.flatMap(BackendDateParser.lenientDate(from:))
    }

    func toHomeTakeover() -> HomeTakeover? {
        guard let title = title?.nonEmptyString, let imageURL = imageURL?.nonEmptyString else { return nil }
        return HomeTakeover(
            active: active ?? false,
            title: title,
            subtitle: subtitle?.nonEmptyString,
            imageURL: imageURL,
            videoURL: videoURL?.nonEmptyString,
            deepLink: deepLink?.nonEmptyString,
            endsAt: endsAt
        )
    }
}

private struct BackendCatalogHomeSectionDTO: Codable, Sendable {
    let id: String
    let title: String
    let kind: HomeSectionKind
    let productIds: [String]
    let categoryId: String?
    let linkMode: HomeSectionLinkMode
    let linkCategoryId: String?
    let layout: HomeSectionLayout
    let isVisible: Bool
    let sortOrder: Int
    let products: [BackendCatalogProductDTO]

    func toHomeProductSection() -> HomeProductSection {
        HomeProductSection(
            id: id,
            title: title,
            kind: kind,
            productIds: productIds,
            categoryId: categoryId,
            linkMode: linkMode,
            linkCategoryId: linkCategoryId,
            layout: layout,
            isVisible: isVisible,
            sortOrder: sortOrder,
            products: products.map { $0.toProduct() }
        )
    }
}

private enum CampaignImageFallbacks {
    private static let urls = [
        "https://images.unsplash.com/photo-1496747611176-843222e1e57c?w=1200&q=80",
        "https://images.unsplash.com/photo-1483985988355-763728e1935b?w=1200&q=80",
        "https://images.unsplash.com/photo-1529139574466-a303027c1d8b?w=1200&q=80",
        "https://images.unsplash.com/photo-1509631179647-0177331693ae?w=1200&q=80"
    ]

    static func url(forTitle title: String, sortOrder: Int) -> String {
        let normalized = title.lowercased()
        if normalized.contains("шинэ") {
            return urls[0]
        }
        if normalized.contains("sale") || normalized.contains("хямд") {
            return urls[1]
        }
        if normalized.contains("street") {
            return urls[2]
        }
        return urls[abs(sortOrder) % urls.count]
    }
}

private extension String {
    var catalogCampaignLinkType: CampaignLinkType {
        switch lowercased() {
        case "category":
            return .category
        case "collection":
            return .collection
        case "product":
            return .product
        case "url", "external":
            return .external
        default:
            return .none
        }
    }

    var nonEmptyString: String? {
        isEmpty ? nil : self
    }
}
