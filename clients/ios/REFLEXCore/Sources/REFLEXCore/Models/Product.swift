import Foundation

/// Preorder ("Урьдчилсан захиалга") arrival window in days after payment.
/// nil on Product means a normal product.
public struct ProductPreorder: Hashable, Codable, Sendable {
    public let etaMinDays: Int
    public let etaMaxDays: Int

    public init(etaMinDays: Int, etaMaxDays: Int) {
        self.etaMinDays = etaMinDays
        self.etaMaxDays = etaMaxDays
    }

    /// "14-21 хоног" style window text for labels.
    public var etaText: String {
        etaMinDays == etaMaxDays ? "\(etaMinDays) хоног" : "\(etaMinDays)-\(etaMaxDays) хоног"
    }
}

public struct Product: Identifiable, Hashable, Codable {
    public let id: UUID
    public let sourceId: String
    public let name: String
    public let description: String
    public let price: Decimal
    public let salePrice: Decimal?
    public let images: [ProductImage]
    public let videoURL: String?
    public let colors: [String]
    public let sizes: [ProductSize]
    public let stock: [String: Int]
    public let isFeatured: Bool
    public let isNewArrival: Bool
    public let categoryId: String?
    public let externalUrl: String?  // Facebook post URL or other external link
    /// Approved-review aggregate (nil / 0 when the product has no reviews yet).
    public let ratingAvg: Double?
    public let ratingCount: Int
    /// Preorder arrival window; nil = normal product.
    public let preorder: ProductPreorder?
    /// Units in paid, uncancelled orders. 0 when the backend does not send it.
    public let soldCount: Int
    /// When set, the sale ends at this time (flash sale). nil = no end.
    public let saleEndsAt: Date?
    /// Backend write time. Every price, stock, sale or rating write stamps it,
    /// so between two copies of one product the newer `updatedAt` is current.
    /// nil for sources without it (Algolia hits, samples).
    public let updatedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case sourceId
        case name
        case description
        case price
        case salePrice
        case images
        case videoURL
        case colors
        case sizes
        case stock
        case isFeatured
        case isNewArrival
        case categoryId
        case externalUrl
        case ratingAvg
        case ratingCount
        case preorder
        case soldCount
        case saleEndsAt
        case updatedAt
    }

    public init(id: UUID = UUID(), sourceId: String? = nil, name: String, description: String, price: Decimal, salePrice: Decimal? = nil, images: [ProductImage], videoURL: String? = nil, colors: [String] = [], sizes: [ProductSize], stock: [String: Int] = [:], isFeatured: Bool, isNewArrival: Bool, categoryId: String? = nil, externalUrl: String? = nil, ratingAvg: Double? = nil, ratingCount: Int = 0, preorder: ProductPreorder? = nil, soldCount: Int = 0, saleEndsAt: Date? = nil, updatedAt: Date? = nil) {
        self.id = id
        self.sourceId = sourceId ?? id.uuidString
        self.name = name
        self.description = description
        self.price = price
        self.salePrice = salePrice
        self.images = images
        self.videoURL = videoURL
        self.colors = colors
        self.sizes = sizes
        self.stock = stock
        self.isFeatured = isFeatured
        self.isNewArrival = isNewArrival
        self.categoryId = categoryId
        self.externalUrl = externalUrl
        self.ratingAvg = ratingAvg
        self.ratingCount = ratingCount
        self.preorder = preorder
        self.soldCount = soldCount
        self.saleEndsAt = saleEndsAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = try container.decode(UUID.self, forKey: .id)
        let decodedSourceId = try container.decodeIfPresent(String.self, forKey: .sourceId)

        self.id = decodedId
        self.sourceId = decodedSourceId ?? decodedId.uuidString
        self.name = try container.decode(String.self, forKey: .name)
        self.description = try container.decode(String.self, forKey: .description)
        self.price = try container.decode(Decimal.self, forKey: .price)
        self.salePrice = try container.decodeIfPresent(Decimal.self, forKey: .salePrice)
        self.images = try container.decodeIfPresent([ProductImage].self, forKey: .images) ?? []
        self.videoURL = try container.decodeIfPresent(String.self, forKey: .videoURL)
        self.colors = try container.decodeIfPresent([String].self, forKey: .colors) ?? []
        self.sizes = try container.decodeIfPresent([ProductSize].self, forKey: .sizes) ?? []
        self.stock = try container.decodeIfPresent([String: Int].self, forKey: .stock) ?? [:]
        self.isFeatured = try container.decodeIfPresent(Bool.self, forKey: .isFeatured) ?? false
        self.isNewArrival = try container.decodeIfPresent(Bool.self, forKey: .isNewArrival) ?? false
        self.categoryId = try container.decodeIfPresent(String.self, forKey: .categoryId)
        self.externalUrl = try container.decodeIfPresent(String.self, forKey: .externalUrl)
        self.ratingAvg = try container.decodeIfPresent(Double.self, forKey: .ratingAvg)
        self.ratingCount = try container.decodeIfPresent(Int.self, forKey: .ratingCount) ?? 0
        self.preorder = try container.decodeIfPresent(ProductPreorder.self, forKey: .preorder)
        self.soldCount = try container.decodeIfPresent(Int.self, forKey: .soldCount) ?? 0
        self.saleEndsAt = try container.decodeIfPresent(Date.self, forKey: .saleEndsAt)
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    // Generate variants from sizes array (deterministic IDs)
    public var variants: [ProductVariant] {
        sizes.enumerated().map { index, size in
            // Create deterministic UUID: keep first 24 chars, replace last 12 with index
            // UUID format: 8-4-4-4-12 (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx)
            let uuidStr = id.uuidString
            let prefix = uuidStr.prefix(24) // "xxxxxxxx-xxxx-xxxx-xxxx-"
            let suffix = String(format: "%012d", index)
            let variantIdString = "\(prefix)\(suffix)"
            return ProductVariant(
                id: UUID(uuidString: variantIdString) ?? id,
                size: size,
                color: colors.first,
                stockCount: max(0, stock[size.rawValue] ?? 0),
                sku: "\(id.uuidString)-\(size.rawValue)"
            )
        }
    }
    public var createdAt: Date { Date() }

    public var displayPrice: String {
        price.formattedAsMoney
    }

    public var displaySalePrice: String? {
        hasDiscount ? salePrice?.formattedAsMoney : nil
    }

    /// "4.6" style aggregate rating for card metadata, nil when unreviewed.
    public var displayRating: String? {
        guard ratingCount > 0, let ratingAvg else { return nil }
        return String(format: "%.1f", ratingAvg)
    }

    /// The one sale rule for every product source (catalog, home, cart,
    /// Algolia hits): a sale price above 0 and below `price`, and no
    /// `saleEndsAt` at or before `now`. A cached or stale copy can still carry
    /// `salePrice` after the end; that sale is over.
    public func isOnSale(at now: Date = Date()) -> Bool {
        guard let salePrice, salePrice > 0, salePrice < price else { return false }
        return saleEndsAt.map { $0 > now } ?? true
    }

    /// What the customer pays at `now`: the sale price while on sale, else `price`.
    public func effectivePrice(at now: Date) -> Decimal {
        isOnSale(at: now) ? (salePrice ?? price) : price
    }

    /// `isOnSale(at:)` for right now; drives badges, sale prices and filters.
    public var hasDiscount: Bool {
        isOnSale()
    }

    /// The sale end time while the sale is still on; drives the flash-sale timer.
    public func flashSaleEnd(now: Date = Date()) -> Date? {
        guard isOnSale(at: now), let saleEndsAt else { return nil }
        return saleEndsAt
    }

    public var effectivePrice: Decimal {
        effectivePrice(at: Date())
    }

    public var discountPercentage: Int? {
        guard hasDiscount, let salePrice else { return nil }
        // Round via doubleValue: NSDecimalNumber.intValue is unreliable for
        // non-integral decimals (returned 0 for real catalog prices).
        let ratio = NSDecimalNumber(decimal: salePrice / price).doubleValue
        let percent = Int(((1 - ratio) * 100).rounded())
        return percent > 0 ? percent : nil
    }

    public var primaryImage: ProductImage? {
        images.first { !$0.isVideo } ?? images.first
    }

    public var mediaItems: [ProductImage] {
        images
    }

    public func mediaItems(for color: String?) -> [ProductImage] {
        let selectedColor = Self.normalizedColorKey(color)
        guard !selectedColor.isEmpty else { return mediaItems }

        let matchingImages = images.filter { image in
            !image.isVideo && Self.normalizedColorKey(image.color) == selectedColor
        }
        guard !matchingImages.isEmpty else { return mediaItems }

        let videos = images.filter(\.isVideo)
        return (matchingImages + videos).sorted { $0.sortOrder < $1.sortOrder }
    }

    private static func normalizedColorKey(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }
}


public struct ProductImage: Identifiable, Hashable, Codable {
    public let id: UUID
    public let url: String
    public let thumbnailURL: String?
    public let color: String?
    public let isVideo: Bool
    public let sortOrder: Int

    public init(id: UUID = UUID(), url: String, thumbnailURL: String? = nil, color: String? = nil, isVideo: Bool = false, sortOrder: Int = 0) {
        self.id = id
        self.url = url
        self.thumbnailURL = thumbnailURL
        self.color = color
        self.isVideo = isVideo
        self.sortOrder = sortOrder
    }
}

public struct ProductVariant: Identifiable, Hashable, Codable {
    public let id: UUID
    public let size: ProductSize
    public let color: String?
    public let stockCount: Int
    public let sku: String

    public init(id: UUID = UUID(), size: ProductSize, color: String? = nil, stockCount: Int, sku: String) {
        self.id = id
        self.size = size
        self.color = color
        self.stockCount = stockCount
        self.sku = sku
    }

    public var isInStock: Bool {
        stockCount > 0
    }

    public var isLowStock: Bool {
        stockCount > 0 && stockCount <= 3
    }
}

public enum ProductSize: String, CaseIterable, Hashable, Codable {
    case one = "ONE"
    case xs = "XS"
    case s = "S"
    case m = "M"
    case l = "L"
    case xl = "XL"
    case xxl = "XXL"
    case xxxl = "XXXL"
    case xxxxl = "XXXXL"
    case size28 = "28"
    case size30 = "30"
    case size32 = "32"
    case size34 = "34"
    case size35 = "35"
    case size36 = "36"
    case size37 = "37"
    case size38 = "38"
    case size39 = "39"
    case size40 = "40"
    case size41 = "41"
    case size42 = "42"
    case size43 = "43"
    case size44 = "44"
    case size45 = "45"
    case size46 = "46"

    public var displayName: String {
        rawValue
    }

    public var isApparelSize: Bool {
        switch self {
        case .xs, .s, .m, .l, .xl, .xxl, .xxxl, .xxxxl:
            return true
        default:
            return false
        }
    }

    public var isShoeSize: Bool {
        switch self {
        case .size35, .size36, .size37, .size38, .size39, .size40, .size41, .size42, .size43, .size44, .size45, .size46:
            return true
        default:
            return false
        }
    }

    public var isWaistSize: Bool {
        switch self {
        case .size28, .size30, .size32, .size34:
            return true
        default:
            return false
        }
    }

    public static func sortedByDisplayOrder<S: Sequence>(_ sizes: S) -> [ProductSize] where S.Element == ProductSize {
        let present = Set(sizes)
        return allCases.filter { present.contains($0) }
    }

    public static func visibleFilterSizes(in products: [Product]) -> [ProductSize] {
        sortedByDisplayOrder(products.flatMap(\.sizes))
    }
}

public extension Product {
    /// The current copy of one product: the newer `updatedAt` wins, and
    /// `catalog` wins ties (a missing time counts as oldest). Home and catalog
    /// refresh on different schedules, so neither source is always newer.
    static func newer(_ other: Product, orCatalog catalog: Product) -> Product {
        (other.updatedAt ?? .distantPast) > (catalog.updatedAt ?? .distantPast) ? other : catalog
    }
}

public extension Array where Element == Product {
    /// Drops repeated products. Each id keeps its first position in this list
    /// (curated order) but shows its current copy: the newest among this
    /// list's copies and the `catalog` copy (see `Product.newer`).
    func uniqued(withCatalog catalog: [Product]) -> [Product] {
        var current: [UUID: Product] = [:]
        for product in self {
            current[product.id] = current[product.id].map { Product.newer(product, orCatalog: $0) } ?? product
        }
        for product in catalog {
            current[product.id] = current[product.id].map { Product.newer($0, orCatalog: product) } ?? product
        }
        var seen: Set<UUID> = []
        return compactMap { product in
            guard seen.insert(product.id).inserted else { return nil }
            return current[product.id]
        }
    }
}

// MARK: - Sample Data
public extension Product {
    static let samples: [Product] = [
        Product(
            id: UUID(),
            name: "Үдэшлэгийн платье",
            description: "Гоёмсог үдэшлэгийн платье, гялалзсан чимэглэлтэй",
            price: 289000,
            salePrice: 199000,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1595777457583-95e059d581b8?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1566174053879-31528523f8ae?w=600&q=80", sortOrder: 1),
                ProductImage(url: "https://images.unsplash.com/photo-1515372039744-b8f02a3ae446?w=600&q=80", sortOrder: 2),
                ProductImage(url: "https://images.unsplash.com/photo-1539008835657-9e8e9680c956?w=600&q=80", sortOrder: 3)
            ],
            sizes: [.s, .m, .l],
            isFeatured: true,
            isNewArrival: true,
            categoryId: nil,
            externalUrl: nil
        ),
        Product(
            id: UUID(),
            name: "Арьсан хүрэм",
            description: "Жинхэнэ арьсан материалтай загварлаг хүрэм",
            price: 450000,
            salePrice: nil,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1551028719-00167b16eac5?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1559551409-dadc959f76b8?w=600&q=80", sortOrder: 1),
                ProductImage(url: "https://images.unsplash.com/photo-1611312449408-fcece27cdbb7?w=600&q=80", sortOrder: 2)
            ],
            sizes: [.m, .l, .xl],
            isFeatured: true,
            isNewArrival: false,
            categoryId: nil,
            externalUrl: nil
        ),
        Product(
            id: UUID(),
            name: "Ноосон цамц",
            description: "Зөөлөн ноосон цамц, өвлийн улиралд тохиромжтой",
            price: 135000,
            salePrice: 89000,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1434389677669-e08b4cac3105?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1576566588028-4147f3842f27?w=600&q=80", sortOrder: 1),
                ProductImage(url: "https://images.unsplash.com/photo-1591047139829-d91aecb6caea?w=600&q=80", sortOrder: 2)
            ],
            sizes: [.xs, .s, .m],
            isFeatured: false,
            isNewArrival: true,
            categoryId: nil,
            externalUrl: nil
        ),
        Product(
            id: UUID(),
            name: "Торгон блуз",
            description: "100% торгон материалтай, оёдолгүй дизайн",
            price: 185000,
            salePrice: nil,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1564257631407-4deb1f99d992?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1598554747436-c9293d6a588f?w=600&q=80", sortOrder: 1)
            ],
            sizes: [.xs, .s, .m, .l],
            isFeatured: true,
            isNewArrival: true,
            categoryId: nil,
            externalUrl: nil
        ),
        Product(
            id: UUID(),
            name: "Өндөр өсгийтэй гутал",
            description: "Арьсан гутал, 8см өсгийтэй",
            price: 245000,
            salePrice: 189000,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1543163521-1bf539c55dd2?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1542291026-7eec264c27ff?w=600&q=80", sortOrder: 1),
                ProductImage(url: "https://images.unsplash.com/photo-1606107557195-0e29a4b5b4aa?w=600&q=80", sortOrder: 2),
                ProductImage(url: "https://images.unsplash.com/photo-1549298916-b41d501d3772?w=600&q=80", sortOrder: 3)
            ],
            sizes: [.size37, .size38, .size39],
            isFeatured: false,
            isNewArrival: false,
            categoryId: "shoes",
            externalUrl: nil
        ),
        Product(
            id: UUID(),
            name: "Даавуун өмд",
            description: "Өндөр бүсэлхийтэй шулуун өмд",
            price: 125000,
            salePrice: nil,
            images: [
                ProductImage(url: "https://images.unsplash.com/photo-1594938298603-c8148c4dae35?w=600&q=80", sortOrder: 0),
                ProductImage(url: "https://images.unsplash.com/photo-1541099649105-f69ad21f3246?w=600&q=80", sortOrder: 1),
                ProductImage(url: "https://images.unsplash.com/photo-1584370848010-d7fe6bc767ec?w=600&q=80", sortOrder: 2)
            ],
            sizes: [.xs, .s, .m, .l, .xl],
            isFeatured: false,
            isNewArrival: true,
            categoryId: nil,
            externalUrl: nil
        )
    ]
}
