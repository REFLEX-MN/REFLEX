import Foundation

/// Mirrors `CouponTypeSchema` in shared/contracts.
public enum CouponType: String, Codable, Hashable, Sendable {
    /// `amount` MNT off the subtotal.
    case amountOff = "amount_off"
    /// Delivery fee becomes 0; `amount` is 0.
    case freeDelivery = "free_delivery"
}

/// Where the signed-in customer stands with a coupon. Always `.none` when signed out.
public enum CouponClaimStatus: String, Codable, Hashable, Sendable {
    case none
    case claimed
    case used
}

/// Customer coupon card from `GET /v1/coupons` and the claim route.
/// Every field past `type` has a default so a thinner payload still decodes.
public struct Coupon: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let type: CouponType
    public let amount: Int
    public let minSubtotal: Int
    public let startsAt: Date?
    public let endsAt: Date?
    public var claimStatus: CouponClaimStatus
    public let soldOut: Bool

    public init(
        id: String,
        title: String,
        type: CouponType,
        amount: Int = 0,
        minSubtotal: Int = 0,
        startsAt: Date? = nil,
        endsAt: Date? = nil,
        claimStatus: CouponClaimStatus = .none,
        soldOut: Bool = false
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.amount = amount
        self.minSubtotal = minSubtotal
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.claimStatus = claimStatus
        self.soldOut = soldOut
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, type, amount, minSubtotal, startsAt, endsAt, claimStatus, soldOut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        type = try container.decode(CouponType.self, forKey: .type)
        amount = try container.decodeIfPresent(Int.self, forKey: .amount) ?? 0
        minSubtotal = try container.decodeIfPresent(Int.self, forKey: .minSubtotal) ?? 0
        startsAt = try container.decodeIfPresent(Date.self, forKey: .startsAt)
        endsAt = try container.decodeIfPresent(Date.self, forKey: .endsAt)
        claimStatus = (try? container.decodeIfPresent(CouponClaimStatus.self, forKey: .claimStatus)) ?? CouponClaimStatus.none
        soldOut = try container.decodeIfPresent(Bool.self, forKey: .soldOut) ?? false
    }

    /// Big line on the card: "-5,000₮" or "Үнэгүй".
    public var headline: String {
        switch type {
        case .amountOff: "-\(Decimal(amount).formattedAsMoney)"
        case .freeDelivery: "Үнэгүй"
        }
    }

    /// Small line on the card: "50,000₮-с дээш" or "хүргэлт".
    public var condition: String {
        let minimum = minSubtotal > 0 ? "\(Decimal(minSubtotal).formattedAsMoney)-с дээш" : nil
        switch type {
        case .amountOff: return minimum ?? "Бүх захиалгад"
        case .freeDelivery: return minimum.map { "хүргэлт · \($0)" } ?? "хүргэлт"
        }
    }

    /// Inside its time window and not spent by this customer.
    public func isLive(at now: Date = Date()) -> Bool {
        guard claimStatus != .used else { return false }
        if let startsAt, startsAt > now { return false }
        if let endsAt, endsAt <= now { return false }
        return true
    }

    /// A signed-in tap on "Авах" can still claim it.
    public var canClaim: Bool {
        claimStatus == .none && !soldOut
    }

    /// Worth showing: already claimed, or still claimable.
    public func isOffered(at now: Date = Date()) -> Bool {
        isLive(at: now) && (claimStatus == .claimed || canClaim)
    }
}

public extension Collection where Element == Coupon {
    /// Best coupon to show next to a price: the biggest amount off that the
    /// price reaches, else a free-delivery coupon it reaches.
    func bestOffer(forPrice price: Decimal, now: Date = Date()) -> Coupon? {
        let fitting = filter { $0.isOffered(at: now) && Decimal($0.minSubtotal) <= price }
        return fitting.filter { $0.type == .amountOff }.max { $0.amount < $1.amount }
            ?? fitting.first { $0.type == .freeDelivery }
    }
}

/// A coupon used on a quote or order. `amount` is the money it saved.
public struct AppliedCoupon: Hashable, Codable, Sendable {
    public let couponId: String
    public let type: CouponType
    public let title: String
    public let amount: Int

    public init(couponId: String, type: CouponType, title: String, amount: Int) {
        self.couponId = couponId
        self.type = type
        self.title = title
        self.amount = amount
    }
}

/// `POST /v1/orders/quote` reply. total = subtotal - discount + deliveryFee.
public struct OrderQuote: Hashable, Decodable, Sendable {
    public let subtotal: Int
    public let deliveryFee: Int
    public let discount: Int
    public let total: Int
    public let appliedCoupons: [AppliedCoupon]

    public init(subtotal: Int, deliveryFee: Int, discount: Int, total: Int, appliedCoupons: [AppliedCoupon]) {
        self.subtotal = subtotal
        self.deliveryFee = deliveryFee
        self.discount = discount
        self.total = total
        self.appliedCoupons = appliedCoupons
    }

    private enum CodingKeys: String, CodingKey {
        case subtotal, deliveryFee, discount, total, appliedCoupons
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        subtotal = try container.decode(Int.self, forKey: .subtotal)
        deliveryFee = try container.decode(Int.self, forKey: .deliveryFee)
        discount = try container.decodeIfPresent(Int.self, forKey: .discount) ?? 0
        total = try container.decode(Int.self, forKey: .total)
        appliedCoupons = try container.decodeIfPresent([AppliedCoupon].self, forKey: .appliedCoupons) ?? []
    }

    /// Ids to send on to checkout.
    public var couponIds: [String] { appliedCoupons.map(\.couponId) }

    /// Delivery money a free-delivery coupon waived (0 when none).
    public var waivedDelivery: Int {
        appliedCoupons.filter { $0.type == .freeDelivery }.reduce(0) { $0 + $1.amount }
    }
}

/// `POST /v1/orders/quote` body. `couponIds` is left out when nil, so the
/// server picks the best claimed coupons itself.
public struct OrderQuoteRequest: Encodable, Sendable {
    public let items: [QPayCheckoutItemRequest]
    public let deliveryOption: String
    public let couponIds: [String]?

    public init(items: [QPayCheckoutItemRequest], deliveryOption: String, couponIds: [String]? = nil) {
        self.items = items
        self.deliveryOption = deliveryOption
        self.couponIds = couponIds
    }
}

/// Coupon error codes from the backend, with short customer messages.
public enum CouponErrorCode: String, CaseIterable, Sendable {
    case changed = "coupon_changed"
    case inUse = "coupon_in_use"
    case minSubtotal = "coupon_min_subtotal"
    case soldOut = "coupon_sold_out"
    case notActive = "coupon_not_active"
    case used = "coupon_used"
    case notClaimed = "coupon_not_claimed"
    case notApplicable = "coupon_not_applicable"
    case comboInvalid = "coupon_combo_invalid"
    case notFound = "coupon_not_found"

    public var message: String {
        switch self {
        case .changed: "Купон өөрчлөгдсөн байна. Дахин оролдоно уу."
        case .inUse: "Энэ купон өөр захиалгад ашиглагдаж байна."
        case .minSubtotal: "Сагсны дүн купоны доод дүнд хүрэхгүй байна."
        case .soldOut: "Купон дууссан байна."
        case .notActive: "Купоны хугацаа болоогүй эсвэл дууссан байна."
        case .used: "Энэ купоныг аль хэдийн ашигласан байна."
        case .notClaimed: "Эхлээд купоноо авна уу."
        case .notApplicable: "Үнэгүй хүргэлтийн купон дэлгүүрээс авахад хамаарахгүй."
        case .comboInvalid: "Эдгээр купоныг хамт ашиглах боломжгүй."
        case .notFound: "Купон олдсонгүй."
        }
    }
}

/// The quote for one exact cart (`key` covers lines, delivery, customer and
/// claimed coupons). `quote` is nil when the backend gave none: signed out,
/// no quote route yet, or an error. Then the cart prices locally and checkout
/// sends no coupons.
public struct CartQuote: Equatable, Sendable {
    public let key: String
    public let quote: OrderQuote?

    public init(key: String, quote: OrderQuote?) {
        self.key = key
        self.quote = quote
    }
}

public extension Optional where Wrapped == CartQuote {
    /// The quote for the cart behind `key`; nil while it loads or when there is none.
    func quote(for key: String) -> OrderQuote? {
        self?.key == key ? self?.quote : nil
    }

    /// Coupon ids a checkout of the cart behind `key` may send. nil means that
    /// cart's quote is still loading, so pay must wait: treating it as "no
    /// coupons" would bill full price. Empty means it settled with no coupons.
    func couponIds(for key: String) -> [String]? {
        guard let settled = self, settled.key == key else { return nil }
        return settled.quote?.couponIds ?? []
    }
}
