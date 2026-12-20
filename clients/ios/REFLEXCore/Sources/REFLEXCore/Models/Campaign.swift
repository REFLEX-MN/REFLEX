import Foundation

public struct Campaign: Identifiable, Hashable {
    public let id: UUID
    public let title: String
    public let subtitle: String?
    public let imageURL: String
    public let videoURL: String?
    public let ctaText: String
    public let linkType: CampaignLinkType
    public let linkId: String?
    public let externalURL: String?
    public let isActive: Bool
    public let sortOrder: Int

    public init(
        id: UUID = UUID(),
        title: String,
        subtitle: String? = nil,
        imageURL: String,
        videoURL: String? = nil,
        ctaText: String,
        linkType: CampaignLinkType,
        linkId: String? = nil,
        externalURL: String? = nil,
        isActive: Bool,
        sortOrder: Int
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.imageURL = imageURL
        self.videoURL = videoURL
        self.ctaText = ctaText
        self.linkType = linkType
        self.linkId = linkId
        self.externalURL = externalURL
        self.isActive = isActive
        self.sortOrder = sortOrder
    }

    public var hasVideo: Bool {
        videoURL != nil
    }
}

// MARK: - v2.1 home content
/// The single campaign cover on the home screen (optional "campaign" field of
/// GET /v1/catalog/home). Wire fields are decoded defensively; entries missing
/// a title or image are dropped, so a value here is always renderable.
public struct HomeCampaign: Equatable, Sendable {
    public let title: String
    public let kicker: String?
    public let imageURL: String
    /// Optional muted looping cover video; imageURL stays the poster/fallback.
    public let videoURL: String?
    public let deepLink: String?

    public init(title: String, kicker: String? = nil, imageURL: String, videoURL: String? = nil, deepLink: String? = nil) {
        self.title = title
        self.kicker = kicker
        self.imageURL = imageURL
        self.videoURL = videoURL
        self.deepLink = deepLink
    }
}

/// Full-screen event takeover (optional "takeover" field of
/// GET /v1/catalog/home). `endsAt` is passed through as given; clients only
/// gate rendering on `active`.
public struct HomeTakeover: Equatable, Sendable {
    public let active: Bool
    public let title: String
    public let subtitle: String?
    public let imageURL: String
    /// Optional muted looping cover video; imageURL stays the poster/fallback.
    public let videoURL: String?
    public let deepLink: String?
    public let endsAt: Date?

    public init(
        active: Bool,
        title: String,
        subtitle: String? = nil,
        imageURL: String,
        videoURL: String? = nil,
        deepLink: String? = nil,
        endsAt: Date? = nil
    ) {
        self.active = active
        self.title = title
        self.subtitle = subtitle
        self.imageURL = imageURL
        self.videoURL = videoURL
        self.deepLink = deepLink
        self.endsAt = endsAt
    }
}

/// Live stream announcement (optional "live" field of GET /v1/catalog/home).
/// The backend only serves it while the switch is on, so a value here is
/// always showable: a small home button linking to the Facebook stream.
public struct HomeLive: Equatable, Sendable {
    public let url: String
    public let title: String?

    public init(url: String, title: String? = nil) {
        self.url = url
        self.title = title
    }
}

public enum CampaignLinkType: String {
    case category
    case product
    case collection
    case external
    case none
}

// MARK: - Sample Data
public extension Campaign {
    static let samples: [Campaign] = [
        Campaign(
            id: UUID(),
            title: "ШИНЭ ИРСЭН",
            subtitle: "2025 ОНЫ ЦУГЛУУЛГА",
            imageURL: "https://images.unsplash.com/photo-1509631179647-0177331693ae?w=1200&q=80",
            videoURL: nil,
            ctaText: "ҮЗЭХ",
            linkType: .category,
            linkId: "new-arrivals",  // Maps to Category.newArrivalsId
            isActive: true,
            sortOrder: 0
        ),
        Campaign(
            id: UUID(),
            title: "SALE",
            subtitle: "70% ХҮРТЭЛ ХЯМДРАЛ",
            imageURL: "https://images.unsplash.com/photo-1445205170230-053b83016050?w=1200&q=80",
            videoURL: nil,
            ctaText: "ХУДАЛДАН АВАХ",
            linkType: .category,
            linkId: "sale",  // Maps to Category.saleId
            isActive: true,
            sortOrder: 1
        ),
        Campaign(
            id: UUID(),
            title: "ӨВЛИЙН ЦУГЛУУЛГА",
            subtitle: "ӨВЛИЙН СОНГОЛТ",
            imageURL: "https://images.unsplash.com/photo-1485968579580-b6d095142e6e?w=1200&q=80",
            videoURL: nil,
            ctaText: "СУДЛАХ",
            linkType: .category,
            linkId: "outerwear",  // Maps to outerwear category
            isActive: true,
            sortOrder: 2
        ),
        Campaign(
            id: UUID(),
            title: "ДААШИНЗ",
            subtitle: "ДААШИНЗНЫ ЦУГЛУУЛГА",
            imageURL: "https://images.unsplash.com/photo-1496747611176-843222e1e57c?w=1200&q=80",
            videoURL: nil,
            ctaText: "ХАРАХ",
            linkType: .category,
            linkId: "dresses",  // Maps to dresses category
            isActive: true,
            sortOrder: 3
        )
    ]
}
