import Foundation

// A sale made outside the app (the shop, Instagram, other sites) that staff
// record in the admin app. Mirrors ManualSaleSchema in shared/contracts.

public enum ManualSaleChannel: String, CaseIterable, Codable, Sendable, Hashable {
    case store
    case instagram
    case facebook
    case shoppy
    case other

    public var label: String {
        switch self {
        case .store: return "Дэлгүүр"
        case .instagram: return "Instagram"
        case .facebook: return "Facebook"
        case .shoppy: return "Shoppy"
        case .other: return "Бусад сайт"
        }
    }
}

public enum ManualSalePayment: String, CaseIterable, Codable, Sendable, Hashable {
    case cash
    case card
    case transfer
    case qpay

    public var label: String {
        switch self {
        case .cash: return "Бэлэн"
        case .card: return "Карт"
        case .transfer: return "Шилжүүлэг"
        case .qpay: return "QPay"
        }
    }
}

public struct ManualSaleItem: Codable, Sendable, Hashable {
    public let productId: String
    public let productName: String
    public let productImageUrl: String?
    public let size: String
    public let color: String?
    public let quantity: Int
    public let unitPrice: Int

    public var lineTotal: Int { unitPrice * quantity }
}

public struct ManualSale: Identifiable, Decodable, Sendable, Hashable {
    public let id: String
    public let items: [ManualSaleItem]
    public let channel: ManualSaleChannel
    public let channelName: String?
    public let paymentMethod: ManualSalePayment
    public let note: String?
    public let total: Int
    public let soldByUid: String
    public let soldByName: String?
    public let voidedAt: Date?
    public let createdAt: Date

    public var isVoided: Bool { voidedAt != nil }

    /// "Zary.mn" for an "other" sale with a site name, else the channel label.
    public var channelLabel: String {
        if channel == .other, let channelName, !channelName.isEmpty {
            return channelName
        }
        return channel.label
    }
}

/// One line of a new sale. `unitPrice` starts at the product's price and
/// staff may lower it for an in-person discount.
public struct ManualSaleLineInput: Encodable, Sendable, Hashable {
    public var productId: String
    public var size: String
    public var color: String?
    public var quantity: Int
    public var unitPrice: Int

    public init(productId: String, size: String, color: String?, quantity: Int, unitPrice: Int) {
        self.productId = productId
        self.size = size
        self.color = color
        self.quantity = quantity
        self.unitPrice = unitPrice
    }
}

public struct ManualSaleInput: Encodable, Sendable, Hashable {
    public var items: [ManualSaleLineInput]
    public var channel: ManualSaleChannel
    public var channelName: String?
    public var paymentMethod: ManualSalePayment
    public var note: String?

    public init(items: [ManualSaleLineInput], channel: ManualSaleChannel, channelName: String?, paymentMethod: ManualSalePayment, note: String?) {
        self.items = items
        self.channel = channel
        self.channelName = channelName
        self.paymentMethod = paymentMethod
        self.note = note
    }
}
