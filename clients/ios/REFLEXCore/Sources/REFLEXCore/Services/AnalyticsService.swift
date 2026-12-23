import Foundation
import FirebaseAnalytics

/// Analytics service for tracking user events and e-commerce metrics
public enum AnalyticsService {
    private static func logEvent(_ name: String, parameters: [String: Any]?) {
        guard !QARuntime.suppressesExternalServices else { return }
        Analytics.logEvent(name, parameters: parameters)
    }

    // MARK: - Screen Tracking

    public static func trackScreen(_ screenName: String, screenClass: String? = nil) {
        logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screenName,
            AnalyticsParameterScreenClass: screenClass ?? screenName
        ])
    }

    // MARK: - Authentication Events

    public static func trackLogin(method: String = "phone") {
        logEvent(AnalyticsEventLogin, parameters: [
            AnalyticsParameterMethod: method
        ])
    }

    public static func trackSignUp(method: String = "phone") {
        logEvent(AnalyticsEventSignUp, parameters: [
            AnalyticsParameterMethod: method
        ])
    }

    public static func trackLogout() {
        logEvent("logout", parameters: nil)
    }

    // MARK: - E-Commerce: Product Events

    public static func trackViewProduct(_ product: Product) {
        let price = product.effectivePrice
        logEvent(AnalyticsEventViewItem, parameters: [
            AnalyticsParameterItemID: product.id.uuidString,
            AnalyticsParameterItemName: product.name,
            AnalyticsParameterItemCategory: product.categoryId ?? "unknown",
            AnalyticsParameterPrice: NSDecimalNumber(decimal: price).doubleValue,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    public static func trackViewProductList(categoryId: String?, products: [Product]) {
        let items = products.prefix(10).map { product in
            [
                AnalyticsParameterItemID: product.id.uuidString,
                AnalyticsParameterItemName: product.name,
                AnalyticsParameterPrice: NSDecimalNumber(decimal: product.effectivePrice).doubleValue
            ] as [String: Any]
        }

        logEvent(AnalyticsEventViewItemList, parameters: [
            AnalyticsParameterItemListID: categoryId ?? "all",
            AnalyticsParameterItemListName: categoryId ?? "All Products",
            AnalyticsParameterItems: items
        ])
    }

    // MARK: - E-Commerce: Cart Events

    public static func trackAddToCart(product: Product, size: String, quantity: Int = 1) {
        logEvent(AnalyticsEventAddToCart, parameters: [
            AnalyticsParameterItemID: product.id.uuidString,
            AnalyticsParameterItemName: product.name,
            AnalyticsParameterItemCategory: product.categoryId ?? "unknown",
            AnalyticsParameterItemVariant: size,
            AnalyticsParameterPrice: NSDecimalNumber(decimal: product.effectivePrice).doubleValue,
            AnalyticsParameterQuantity: quantity,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    public static func trackRemoveFromCart(product: Product, size: String, quantity: Int = 1) {
        logEvent(AnalyticsEventRemoveFromCart, parameters: [
            AnalyticsParameterItemID: product.id.uuidString,
            AnalyticsParameterItemName: product.name,
            AnalyticsParameterItemVariant: size,
            AnalyticsParameterQuantity: quantity,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    public static func trackViewCart(items: [CartItem], total: Decimal) {
        let cartItems = items.prefix(10).map { item in
            [
                AnalyticsParameterItemID: item.product.id.uuidString,
                AnalyticsParameterItemName: item.product.name,
                AnalyticsParameterItemVariant: item.variant.size.rawValue,
                AnalyticsParameterQuantity: item.quantity,
                AnalyticsParameterPrice: NSDecimalNumber(decimal: item.product.salePrice ?? item.product.price).doubleValue
            ] as [String: Any]
        }

        logEvent(AnalyticsEventViewCart, parameters: [
            AnalyticsParameterItems: cartItems,
            AnalyticsParameterValue: NSDecimalNumber(decimal: total).doubleValue,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    // MARK: - E-Commerce: Checkout Events

    public static func trackBeginCheckout(items: [CartItem], total: Decimal) {
        let cartItems = items.prefix(10).map { item in
            [
                AnalyticsParameterItemID: item.product.id.uuidString,
                AnalyticsParameterItemName: item.product.name,
                AnalyticsParameterQuantity: item.quantity,
                AnalyticsParameterPrice: NSDecimalNumber(decimal: item.product.salePrice ?? item.product.price).doubleValue
            ] as [String: Any]
        }

        logEvent(AnalyticsEventBeginCheckout, parameters: [
            AnalyticsParameterItems: cartItems,
            AnalyticsParameterValue: NSDecimalNumber(decimal: total).doubleValue,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    public static func trackAddPaymentInfo(paymentMethod: String) {
        logEvent(AnalyticsEventAddPaymentInfo, parameters: [
            AnalyticsParameterPaymentType: paymentMethod
        ])
    }

    public static func trackPurchase(order: Order) {
        logEvent(AnalyticsEventPurchase, parameters: purchaseParameters(for: order))
    }

    static func purchaseParameters(for order: Order) -> [String: Any] {
        let purchaseItems = order.items.map { item in
            [
                AnalyticsParameterItemID: item.productId.uuidString,
                AnalyticsParameterItemName: item.productName,
                AnalyticsParameterItemVariant: item.size,
                AnalyticsParameterQuantity: item.quantity,
                AnalyticsParameterPrice: NSDecimalNumber(decimal: item.price).doubleValue
            ] as [String: Any]
        }

        return [
            AnalyticsParameterTransactionID: order.id,
            AnalyticsParameterValue: NSDecimalNumber(decimal: order.total).doubleValue,
            AnalyticsParameterCurrency: "MNT",
            AnalyticsParameterItems: purchaseItems
        ]
    }

    // MARK: - Search Events

    public static func trackSearch(query: String, resultsCount: Int) {
        logEvent(AnalyticsEventSearch, parameters: [
            AnalyticsParameterSearchTerm: query,
            "results_count": resultsCount
        ])
    }

    // MARK: - Favorites Events

    public static func trackAddToWishlist(product: Product) {
        logEvent(AnalyticsEventAddToWishlist, parameters: [
            AnalyticsParameterItemID: product.id.uuidString,
            AnalyticsParameterItemName: product.name,
            AnalyticsParameterItemCategory: product.categoryId ?? "unknown",
            AnalyticsParameterPrice: NSDecimalNumber(decimal: product.effectivePrice).doubleValue,
            AnalyticsParameterCurrency: "MNT"
        ])
    }

    public static func trackRemoveFromWishlist(productId: String) {
        logEvent("remove_from_wishlist", parameters: [
            AnalyticsParameterItemID: productId
        ])
    }

    // MARK: - User Properties

    public static func setUserProperties(userId: String?, isAdmin: Bool = false) {
        guard !QARuntime.suppressesExternalServices else { return }
        Analytics.setUserID(userId)
        Analytics.setUserProperty(isAdmin ? "admin" : "customer", forName: "user_role")
    }

    public static func clearUserProperties() {
        guard !QARuntime.suppressesExternalServices else { return }
        Analytics.setUserID(nil)
        Analytics.setUserProperty(nil, forName: "user_role")
    }

    // MARK: - Custom Events

    public static func trackShareProduct(productId: String, method: String) {
        logEvent(AnalyticsEventShare, parameters: [
            AnalyticsParameterItemID: productId,
            AnalyticsParameterMethod: method,
            AnalyticsParameterContentType: "product"
        ])
    }

    public static func trackSelectCategory(categoryId: String, categoryName: String) {
        logEvent(AnalyticsEventSelectContent, parameters: [
            AnalyticsParameterContentType: "category",
            AnalyticsParameterItemID: categoryId,
            AnalyticsParameterItemName: categoryName
        ])
    }

    public static func trackAppOpen() {
        logEvent(AnalyticsEventAppOpen, parameters: nil)
    }

    // MARK: - Cart Abandonment Events

    public static func trackCartAbandoned(items: [CartItem], totalValue: Decimal) {
        let cartItems = items.prefix(10).map { item in
            [
                AnalyticsParameterItemID: item.product.id.uuidString,
                AnalyticsParameterItemName: item.product.name,
                AnalyticsParameterQuantity: item.quantity,
                AnalyticsParameterPrice: NSDecimalNumber(decimal: item.product.salePrice ?? item.product.price).doubleValue
            ] as [String: Any]
        }

        logEvent("cart_abandoned", parameters: [
            AnalyticsParameterItems: cartItems,
            AnalyticsParameterValue: NSDecimalNumber(decimal: totalValue).doubleValue,
            AnalyticsParameterCurrency: "MNT",
            "items_count": items.count
        ])
    }

    public static func trackCheckoutAbandoned(step: String, items: [CartItem], totalValue: Decimal) {
        logEvent("checkout_abandoned", parameters: [
            "checkout_step": step,
            AnalyticsParameterValue: NSDecimalNumber(decimal: totalValue).doubleValue,
            AnalyticsParameterCurrency: "MNT",
            "items_count": items.count
        ])
    }

    public static func trackPaymentFailed(orderId: String, error: String) {
        logEvent("payment_failed", parameters: [
            AnalyticsParameterTransactionID: orderId,
            "error_message": error
        ])
    }

    public static func trackPaymentTimeout(orderId: String) {
        logEvent("payment_timeout", parameters: [
            AnalyticsParameterTransactionID: orderId
        ])
    }

    public static func trackOrderFinalizeStarted(
        orderId: String,
        invoiceId: String,
        hasUserId: Bool,
        itemCount: Int,
        total: Decimal,
        deliveryOption: String
    ) {
        logEvent("order_finalize_started", parameters: [
            AnalyticsParameterTransactionID: orderId,
            "invoice_id": invoiceId,
            "has_user_id": hasUserId,
            "item_count": itemCount,
            AnalyticsParameterValue: NSDecimalNumber(decimal: total).doubleValue,
            "delivery_option": deliveryOption
        ])
    }

    public static func trackOrderFinalizeFailed(
        orderId: String,
        invoiceId: String,
        hasUserId: Bool,
        itemCount: Int,
        total: Decimal,
        deliveryOption: String,
        error: String
    ) {
        logEvent("order_finalize_failed", parameters: [
            AnalyticsParameterTransactionID: orderId,
            "invoice_id": invoiceId,
            "has_user_id": hasUserId,
            "item_count": itemCount,
            AnalyticsParameterValue: NSDecimalNumber(decimal: total).doubleValue,
            "delivery_option": deliveryOption,
            "error_message": error
        ])
    }

    public static func trackOrderFinalizeRetry(orderId: String, invoiceId: String) {
        logEvent("order_finalize_retry", parameters: [
            AnalyticsParameterTransactionID: orderId,
            "invoice_id": invoiceId
        ])
    }

    public static func trackOrderFinalizeSuccess(orderId: String, invoiceId: String) {
        logEvent("order_finalize_success", parameters: [
            AnalyticsParameterTransactionID: orderId,
            "invoice_id": invoiceId
        ])
    }

    // MARK: - Filter & Search Events

    public static func trackFilterApplied(
        sizes: [String],
        sortOption: String,
        priceRange: (min: Double, max: Double)?,
        categoryId: String?
    ) {
        var params: [String: Any] = [
            "sizes": sizes.joined(separator: ","),
            "sort_option": sortOption
        ]

        if let range = priceRange {
            params["price_min"] = range.min
            params["price_max"] = range.max
        }

        if let category = categoryId {
            params[AnalyticsParameterItemCategory] = category
        }

        logEvent("filter_applied", parameters: params)
    }

    public static func trackSearchNoResults(query: String) {
        logEvent("search_no_results", parameters: [
            AnalyticsParameterSearchTerm: query
        ])
    }

    public static func trackSizeGuideViewed(productId: String? = nil) {
        var params: [String: Any] = [:]
        if let productId = productId {
            params[AnalyticsParameterItemID] = productId
        }
        logEvent("size_guide_viewed", parameters: params.isEmpty ? nil : params)
    }

    public static func trackProductDetailSectionToggled(section: String, expanded: Bool) {
        logEvent("pdp_section_toggled", parameters: [
            "section": section,
            "expanded": expanded
        ])
    }

    // MARK: - Conversion Funnel Events

    public static func trackFunnelStep(step: String, products: [Product]? = nil, value: Decimal? = nil) {
        var params: [String: Any] = ["funnel_step": step]

        if let products = products {
            params["products_count"] = products.count
        }

        if let value = value {
            params[AnalyticsParameterValue] = NSDecimalNumber(decimal: value).doubleValue
            params[AnalyticsParameterCurrency] = "MNT"
        }

        logEvent("conversion_funnel", parameters: params)
    }
}
