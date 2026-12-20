import Foundation

enum AdminNotificationRouting {
    static let pendingOrderIdKey = "admin_pending_order_notification_id"
}

extension Notification.Name {
    static let adminDeepLinkToOrders = Notification.Name("adminDeepLinkToOrders")
    static let adminDeviceTokenDidRegister = Notification.Name("adminDeviceTokenDidRegister")
}

enum AdminNotificationRouter {
    @MainActor static weak var appState: AdminAppState?

    @MainActor
    static func handle(userInfo: [AnyHashable: Any]) {
        guard AdminNotificationPayload.isNewOrderAlert(userInfo) else { return }
        let orderId = AdminNotificationPayload.orderId(from: userInfo)
        if let appState {
            appState.routeToOrderNotification(orderId: orderId)
            return
        }

        let routeValue = (orderId?.isEmpty == false) ? orderId! : "orders"
        UserDefaults.standard.set(routeValue, forKey: AdminNotificationRouting.pendingOrderIdKey)
    }
}

enum AdminNotificationPayload {
    static func flattened(_ userInfo: [AnyHashable: Any]) -> [String: String] {
        var values: [String: String] = [:]

        func absorb(_ dictionary: [AnyHashable: Any]) {
            for (key, value) in dictionary {
                let keyString = String(describing: key).trimmingCharacters(in: .whitespacesAndNewlines)
                if let string = value as? String {
                    values[keyString] = string
                } else if let nested = value as? [AnyHashable: Any] {
                    absorb(nested)
                } else if let number = value as? NSNumber {
                    values[keyString] = number.stringValue
                }
            }
        }

        absorb(userInfo)
        return values
    }

    static func orderId(from userInfo: [AnyHashable: Any]) -> String? {
        let flat = flattened(userInfo)
        let direct = flat["orderId"] ?? flat["order_id"]
        if let direct, !direct.isEmpty {
            return direct
        }

        let deepLink = flat["deepLink"] ?? flat["deep_link"]
        guard let deepLink,
              let url = URL(string: deepLink),
              url.scheme == "reflex-admin",
              url.host == "orders" else {
            return nil
        }

        let orderId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return orderId.isEmpty ? nil : orderId
    }

    static func isNewOrderAlert(_ userInfo: [AnyHashable: Any]) -> Bool {
        let flat = flattened(userInfo)
        let typeString = flat["type"] ?? flat["notification_type"] ?? ""
        if typeString == "admin_new_order" {
            return true
        }
        if flat["target"] == "admin_orders" {
            return true
        }
        return notificationTitle(userInfo) == "Шинэ захиалга"
    }

    static func notificationTitle(_ userInfo: [AnyHashable: Any]) -> String? {
        if let aps = userInfo["aps"] as? [AnyHashable: Any] {
            if let alert = aps["alert"] as? [AnyHashable: Any],
               let title = alert["title"] as? String {
                return title
            }
            if let title = aps["alert"] as? String {
                return title
            }
        }
        return flattened(userInfo)["title"]
    }

}
