import Foundation

public enum CustomerDeepLink: Equatable, Sendable {
    case home
    case product(String)
    case category(String)
    /// Hand-picked product group from a home section, by section id.
    case collection(String)
    case orders(String?)

    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil else { return nil }
        let path = components.percentEncodedPath.split(separator: "/").compactMap {
            String($0).removingPercentEncoding
        }
        let route: [String]
        switch components.scheme?.lowercased() {
        case "reflex":
            guard let host = components.host, components.port == nil else { return nil }
            route = [host] + path
        case "https":
            guard components.host?.lowercased() == "shop.example.invalid",
                  components.port == nil || components.port == 443 else { return nil }
            route = path
        default:
            return nil
        }
        guard route.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." &&
                $0.rangeOfCharacter(from: .whitespacesAndNewlines) == nil &&
                !$0.contains("/") && !$0.contains("\\")
        }) else { return nil }
        switch (route.first?.lowercased(), route.count) {
        case ("home", 1): self = .home
        case ("product", 2): self = .product(route[1])
        case ("category", 2): self = .category(route[1])
        case ("collection", 2): self = .collection(route[1])
        case ("order", 2), ("orders", 2): self = .orders(route[1])
        case ("orders", 1): self = .orders(nil)
        case ("sale", 1), ("promotion", 1): self = .category("sale")
        case ("new-arrivals", 1): self = .category("new-arrivals")
        default: return nil
        }
    }

    /// Explicit destinations take precedence over broad notification categories.
    public init?(notificationPayload payload: [String: String]) {
        func value(_ keys: String...) -> String? {
            keys.compactMap { payload[$0]?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
        }
        if let rawURL = value("deepLink", "deep_link"),
           let url = URL(string: rawURL), let route = Self(url: url) {
            self = route
            return
        }
        switch value("type", "notification_type") {
        case "order_update":
            self = .orders(value("orderId", "order_id", "relatedOrderId", "related_order_id"))
        case "stock_alert":
            guard let id = value("productId", "product_id") else { return nil }
            self = .product(id)
        case "new_arrival":
            if let id = value("productId", "product_id", "relatedProductId", "related_product_id") {
                self = .product(id)
            } else {
                self = .category("new-arrivals")
            }
        case "promotion":
            self = .category(value("categoryId", "category_id") ?? "sale")
        default: return nil
        }
    }
}
