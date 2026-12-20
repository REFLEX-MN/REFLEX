import XCTest
@testable import REFLEXCore

final class CustomerDeepLinkTests: XCTestCase {
    func testSupportedRoutesOnBothLocalContractSchemes() throws {
        let routes: [(String, CustomerDeepLink)] = [
            ("home", .home),
            ("product/dress-1", .product("dress-1")),
            ("category/dresses", .category("dresses")),
            ("collection/autumn-2026", .collection("autumn-2026")),
            ("order/order-1", .orders("order-1")),
            ("orders", .orders(nil)),
            ("orders/order-1", .orders("order-1")),
            ("sale", .category("sale")),
            ("new-arrivals", .category("new-arrivals")),
        ]
        for prefix in ["reflex://", "https://shop.example.invalid/"] {
            for (path, route) in routes {
                let url = try XCTUnwrap(URL(string: prefix + path))
                XCTAssertEqual(CustomerDeepLink(url: url), route, url.absoluteString)
            }
        }
    }

    func testUnassociatedHostsAndMalformedRoutesAreRejected() throws {
        for raw in [
            "https://reflex.example/orders", "https://auth.example.invalid/orders",
            "https://shop.example.invalid.evil.example/orders", "http://shop.example.invalid/orders",
            "https://user@shop.example.invalid/orders", "https://shop.example.invalid:444/orders",
            "reflex://order", "reflex://product", "reflex://category", "reflex://collection", "reflex://order/a/b",
            "reflex://product/a%2Fb", "reflex://order/%20", "reflex://order/%2E%2E",
        ] {
            XCTAssertNil(CustomerDeepLink(url: try XCTUnwrap(URL(string: raw))), raw)
        }
    }

    func testExistingPromotionAliasAndTrackingQuery() throws {
        XCTAssertEqual(CustomerDeepLink(url: try XCTUnwrap(URL(string: "reflex://promotion"))), .category("sale"))
        XCTAssertEqual(CustomerDeepLink(url: try XCTUnwrap(URL(string: "https://shop.example.invalid/order/abc?source=notification"))), .orders("abc"))
    }

    func testNotificationDestinations() {
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "stock_alert", "productId": "dress-1"]), .product("dress-1"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["notification_type": "new_arrival", "product_id": "dress-2"]), .product("dress-2"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "new_arrival"]), .category("new-arrivals"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "promotion"]), .category("sale"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "order_update", "order_id": "order-1"]), .orders("order-1"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "order_update"]), .orders(nil))
        XCTAssertNil(CustomerDeepLink(notificationPayload: ["type": "stock_alert"]))
        XCTAssertNil(CustomerDeepLink(notificationPayload: ["type": "system", "deepLink": "https://evil.example/home"]))
    }

    func testExplicitLiveAndProductTargetsOverridePromotionFallback() {
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "promotion", "deepLink": "reflex://home"]), .home)
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["type": "promotion", "deep_link": "reflex://product/dress-1"]), .product("dress-1"))
        XCTAssertEqual(CustomerDeepLink(notificationPayload: ["deepLink": "reflex://product/dress-1", "type": "stock_alert"]), .product("dress-1"))
    }
}
