import Foundation

// MARK: - Cart Item Model
public struct CartItem: Identifiable, Codable {
    public let id: UUID
    public let product: Product
    public let variant: ProductVariant
    public var quantity: Int

    public init(id: UUID = UUID(), product: Product, variant: ProductVariant, quantity: Int) {
        self.id = id
        self.product = product
        self.variant = variant
        self.quantity = quantity
    }

    public var totalPrice: Decimal {
        product.effectivePrice * Decimal(quantity)
    }

    public var displayTotalPrice: String {
        totalPrice.formattedAsMoney
    }

    public static let samples: [CartItem] = [
        CartItem(
            id: UUID(),
            product: Product.samples[0],
            variant: ProductVariant(id: UUID(), size: .m, color: "Black", stockCount: 5, sku: "SAMPLE-1"),
            quantity: 1
        ),
        CartItem(
            id: UUID(),
            product: Product.samples[1],
            variant: ProductVariant(id: UUID(), size: .s, color: "Brown", stockCount: 3, sku: "SAMPLE-2"),
            quantity: 2
        )
    ]
}

/// Applies the saved checkout source and paid quantities to the current cart.
public struct CheckoutCartUpdate {
    struct Line: Codable {
        let id: UUID
        let productId: UUID
        let size: String
        let color: String?
        let quantity: Int

        init(_ item: CartItem) {
            id = item.id
            productId = UUID(uuidString: item.product.sourceId) ?? item.product.sourceId.deterministicUUID
            size = item.variant.size.rawValue
            // The backend fills an omitted color when the product has just one.
            color = item.variant.color ?? (item.product.colors.count == 1 ? item.product.colors.first : nil)
            quantity = item.quantity
        }

        func matches(_ item: OrderItem) -> Bool {
            productId == item.productId && size == item.size && normalizedColor == Self.normalize(item.color)
        }

        func matches(_ item: CartItem) -> Bool {
            let line = Line(item)
            return id == line.id && productId == line.productId && size == line.size && normalizedColor == line.normalizedColor
        }

        private var normalizedColor: String { Self.normalize(color) }

        private static func normalize(_ color: String?) -> String {
            color?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
    }

    let paidItems: [OrderItem]
    let originalLines: [Line]?
    let clearCartOnSuccess: Bool

    public func applying(to cart: [CartItem]) -> [CartItem] {
        guard clearCartOnSuccess else { return cart }
        var remainingCart = cart
        var paidQuantities = paidItems.map { max(0, $0.quantity) }
        // Older attempts have no line IDs. Match their paid variants and quantities.
        for line in originalLines ?? cart.map(Line.init) {
            var quantityToRemove = 0
            for index in paidItems.indices where line.matches(paidItems[index]) {
                let quantity = min(max(0, line.quantity - quantityToRemove), paidQuantities[index])
                quantityToRemove += quantity
                paidQuantities[index] -= quantity
            }
            // Consume the paid quantity even if the original line was removed or changed.
            // It must never spill into a new line for the same product.
            guard let index = remainingCart.firstIndex(where: { line.matches($0) }) else { continue }
            remainingCart[index].quantity = max(0, remainingCart[index].quantity - quantityToRemove)
        }
        return remainingCart.filter { $0.quantity > 0 }
    }
}
