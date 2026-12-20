import Foundation

public struct HomeSettings: Equatable, Codable, Sendable {
    public var featuredHeader: String
    public var featuredProductIds: [String]
    public var featuredLinkMode: FeaturedLinkMode
    public var featuredHeroCampaignId: String?
    public var featuredCustomCategoryId: String
    public var showFeaturedSection: Bool
    public var showNewArrivalsSection: Bool
    public var showSaleSection: Bool
    public var showRecentlyViewedSection: Bool
    public var homeSections: [HomeSectionSettings]

    public init(
        featuredHeader: String = "Трэнд",
        featuredProductIds: [String] = [],
        featuredLinkMode: FeaturedLinkMode = .sameAsHero,
        featuredHeroCampaignId: String? = nil,
        featuredCustomCategoryId: String = Category.allId,
        showFeaturedSection: Bool = true,
        showNewArrivalsSection: Bool = true,
        showSaleSection: Bool = true,
        showRecentlyViewedSection: Bool = true,
        homeSections: [HomeSectionSettings] = []
    ) {
        self.featuredHeader = featuredHeader
        self.featuredProductIds = featuredProductIds
        self.featuredLinkMode = featuredLinkMode
        self.featuredHeroCampaignId = featuredHeroCampaignId
        self.featuredCustomCategoryId = featuredCustomCategoryId
        self.showFeaturedSection = showFeaturedSection
        self.showNewArrivalsSection = showNewArrivalsSection
        self.showSaleSection = showSaleSection
        self.showRecentlyViewedSection = showRecentlyViewedSection
        self.homeSections = homeSections
    }

    public static let `default` = HomeSettings()

    private enum CodingKeys: String, CodingKey {
        case featuredHeader
        case featuredProductIds
        case featuredLinkMode
        case featuredHeroCampaignId
        case featuredCustomCategoryId
        case showFeaturedSection
        case showNewArrivalsSection
        case showSaleSection
        case showRecentlyViewedSection
        case homeSections
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        featuredHeader = try container.decodeIfPresent(String.self, forKey: .featuredHeader) ?? "Трэнд"
        featuredProductIds = try container.decodeIfPresent([String].self, forKey: .featuredProductIds) ?? []
        let rawFeaturedLinkMode = try container.decodeIfPresent(String.self, forKey: .featuredLinkMode)
        featuredLinkMode = FeaturedLinkMode(backendValue: rawFeaturedLinkMode)
        featuredHeroCampaignId = try container.decodeIfPresent(String.self, forKey: .featuredHeroCampaignId)
        featuredCustomCategoryId = try container.decodeIfPresent(String.self, forKey: .featuredCustomCategoryId) ?? Category.allId
        showFeaturedSection = try container.decodeIfPresent(Bool.self, forKey: .showFeaturedSection) ?? true
        showNewArrivalsSection = try container.decodeIfPresent(Bool.self, forKey: .showNewArrivalsSection) ?? true
        showSaleSection = try container.decodeIfPresent(Bool.self, forKey: .showSaleSection) ?? true
        showRecentlyViewedSection = try container.decodeIfPresent(Bool.self, forKey: .showRecentlyViewedSection) ?? true
        homeSections = try container.decodeIfPresent([HomeSectionSettings].self, forKey: .homeSections) ?? []
    }
}

public enum FeaturedLinkMode: String, Codable, CaseIterable, Sendable {
    case sameAsHero = "same_as_hero"
    case custom

    init(backendValue: String?) {
        switch backendValue?.lowercased() {
        case "custom", "custom_category", "custom_products":
            self = .custom
        default:
            self = .sameAsHero
        }
    }
}

public struct HomeSectionSettings: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var title: String
    public var kind: HomeSectionKind
    public var productIds: [String]
    public var categoryId: String?
    public var linkMode: HomeSectionLinkMode
    public var linkCategoryId: String?
    public var layout: HomeSectionLayout
    public var isVisible: Bool
    public var sortOrder: Int

    public init(
        id: String,
        title: String,
        kind: HomeSectionKind = .manual,
        productIds: [String] = [],
        categoryId: String? = nil,
        linkMode: HomeSectionLinkMode = .all,
        linkCategoryId: String? = nil,
        layout: HomeSectionLayout = .horizontal,
        isVisible: Bool = true,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.productIds = productIds
        self.categoryId = categoryId
        self.linkMode = linkMode
        self.linkCategoryId = linkCategoryId
        self.layout = layout
        self.isVisible = isVisible
        self.sortOrder = sortOrder
    }
}

public struct HomeProductSection: Identifiable, Equatable, Codable {
    public var id: String
    public var title: String
    public var kind: HomeSectionKind
    public var productIds: [String]
    public var categoryId: String?
    public var linkMode: HomeSectionLinkMode
    public var linkCategoryId: String?
    public var layout: HomeSectionLayout
    public var isVisible: Bool
    public var sortOrder: Int
    public var products: [Product]
}

public enum HomeSectionKind: String, Codable, CaseIterable, Sendable {
    case manual
    case featured
    case newArrivals = "new_arrivals"
    case sale
    case recentlyViewed = "recently_viewed"
    case recommended
    case category
}

public enum HomeSectionLayout: String, Codable, CaseIterable, Sendable {
    case horizontal
    case showcase
}

public enum HomeSectionLinkMode: String, Codable, CaseIterable, Sendable {
    case none
    case all
    case category
    case newArrivals = "new_arrivals"
    case sale
}
