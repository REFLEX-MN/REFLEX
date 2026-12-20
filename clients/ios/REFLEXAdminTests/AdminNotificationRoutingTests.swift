import XCTest
@testable import REFLEXAdmin

final class AdminNotificationRoutingTests: XCTestCase {
    func testOrderIdFromPushPayload() {
        let userInfo: [AnyHashable: Any] = [
            "type": "admin_new_order",
            "orderId": "order_abc123",
            "deepLink": "reflex-admin://orders/order_abc123"
        ]

        XCTAssertEqual(AdminNotificationPayload.orderId(from: userInfo), "order_abc123")
        XCTAssertTrue(AdminNotificationPayload.isNewOrderAlert(userInfo))
    }

    func testOrderIdFromDeepLinkOnly() {
        let userInfo: [AnyHashable: Any] = [
            "notification_type": "admin_new_order",
            "deep_link": "reflex-admin://orders/order_xyz"
        ]

        XCTAssertEqual(AdminNotificationPayload.orderId(from: userInfo), "order_xyz")
    }

    func testOrderIdFromNestedPayload() {
        let userInfo: [AnyHashable: Any] = [
            "data": [
                "type": "admin_new_order",
                "orderId": "order_nested"
            ]
        ]

        XCTAssertEqual(AdminNotificationPayload.orderId(from: userInfo), "order_nested")
        XCTAssertTrue(AdminNotificationPayload.isNewOrderAlert(userInfo))
    }
}
