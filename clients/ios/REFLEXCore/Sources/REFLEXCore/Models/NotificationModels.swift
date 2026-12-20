import Foundation

extension Notification.Name {
    public static let deviceInstallationDidRegister = Notification.Name("deviceInstallationDidRegister")
    public static let deviceTokenDidCache = Notification.Name("deviceTokenDidCache")
}

// MARK: - Notification Preferences

public struct NotificationPreferences: Codable, Equatable, Sendable {
    public var orderUpdates: Bool = true
    public var promotions: Bool = true
    public var newArrivals: Bool = false

    enum CodingKeys: String, CodingKey {
        case orderUpdates = "order_updates"
        case promotions
        case newArrivals = "new_arrivals"
    }
}

// MARK: - Notification Type

public struct AdminPushRegistrationStatus: Decodable, Sendable {
    public let adminAppId: String
    public let customerAppId: String?
    public let adminInstallationCount: Int
    public let customerInstallationCount: Int?
    public let pushReadyInstallationCount: Int?
    public let activeInstallationCount: Int
    public let registeredAppIds: [String]

    public init(
        adminAppId: String,
        customerAppId: String?,
        adminInstallationCount: Int,
        customerInstallationCount: Int?,
        pushReadyInstallationCount: Int?,
        activeInstallationCount: Int,
        registeredAppIds: [String]
    ) {
        self.adminAppId = adminAppId
        self.customerAppId = customerAppId
        self.adminInstallationCount = adminInstallationCount
        self.customerInstallationCount = customerInstallationCount
        self.pushReadyInstallationCount = pushReadyInstallationCount
        self.activeInstallationCount = activeInstallationCount
        self.registeredAppIds = registeredAppIds
    }
}

public struct AdminDeviceInstallationResponse: Decodable, Sendable {
    public let id: String
    public let tokenHash: String
    public let isActive: Bool
    public let adminAppId: String

    public init(id: String, tokenHash: String, isActive: Bool, adminAppId: String) {
        self.id = id
        self.tokenHash = tokenHash
        self.isActive = isActive
        self.adminAppId = adminAppId
    }
}

public struct AdminPushTestResult: Decodable, Sendable {
    public let orderId: String
    public let adminAppId: String
    public let adminInstallationCount: Int
    public let customerInstallationCount: Int?
    public let pushReadyInstallationCount: Int?
    public let successCount: Int
    public let failureCount: Int
    public let usedFallbackPush: Bool
    public let delivered: Bool
    public let reason: String?

    public init(
        orderId: String,
        adminAppId: String,
        adminInstallationCount: Int,
        customerInstallationCount: Int? = nil,
        pushReadyInstallationCount: Int? = nil,
        successCount: Int,
        failureCount: Int,
        usedFallbackPush: Bool,
        delivered: Bool,
        reason: String?
    ) {
        self.orderId = orderId
        self.adminAppId = adminAppId
        self.adminInstallationCount = adminInstallationCount
        self.customerInstallationCount = customerInstallationCount
        self.pushReadyInstallationCount = pushReadyInstallationCount
        self.successCount = successCount
        self.failureCount = failureCount
        self.usedFallbackPush = usedFallbackPush
        self.delivered = delivered
        self.reason = reason
    }
}

public enum NotificationType: String, Codable, Sendable {
    case orderUpdate = "order_update"
    case promotion = "promotion"
    case newArrival = "new_arrival"
    case adminNewOrder = "admin_new_order"
    case system = "system"
    case general = "general"

    public var localizedTitle: String {
        switch self {
        case .orderUpdate: return "Захиалгын мэдээлэл"
        case .promotion: return "Урамшуулал"
        case .newArrival: return "Шинэ бүтээгдэхүүн"
        case .adminNewOrder: return "Шинэ захиалга"
        case .system, .general: return "Мэдэгдэл"
        }
    }

    public var iconName: String {
        switch self {
        case .orderUpdate: return "bag.fill"
        case .promotion: return "tag.fill"
        case .newArrival: return "sparkles"
        case .adminNewOrder: return "bag.fill"
        case .system, .general: return "bell.fill"
        }
    }
}

// MARK: - App Notification (from Firebase)

public struct AppNotification: Identifiable, Codable, Sendable {
    public let id: String
    public let title: String
    public let message: String
    public let image: String?
    public let notificationType: NotificationType
    public let targetUserId: String?
    public let relatedOrderId: String?
    public let relatedProductId: String?
    public var isRead: Bool
    public let deepLink: String?
    public let sentAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, message, image
        case notificationType = "notification_type"
        case targetUserId = "target_user_id"
        case relatedOrderId = "related_order_id"
        case relatedProductId = "related_product_id"
        case isRead = "is_read"
        case deepLink = "deep_link"
        case sentAt = "sent_at"
    }
}

// MARK: - Device Token

public struct DeviceToken: Codable, Sendable {
    public let id: String?
    public let userId: String
    public let token: String
    public let platform: String
    public let isActive: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case token, platform
        case isActive = "is_active"
    }

    public init(userId: String, token: String) {
        self.id = nil
        self.userId = userId
        self.token = token
        self.platform = "ios"
        self.isActive = true
    }
}

// MARK: - In-app notification feed (GET /v1/notifications)

public struct InAppNotificationRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let userId: String
    public let type: String
    public let title: String
    public let body: String
    public let payload: [String: String]
    public let isRead: Bool
    public let createdAt: Date

    public var isAdminNewOrder: Bool {
        if type == NotificationType.adminNewOrder.rawValue {
            return true
        }
        if title == "Шинэ захиалга" || title.hasPrefix("Шинэ захиалга") {
            return true
        }
        if payload["type"] == NotificationType.adminNewOrder.rawValue {
            return true
        }
        if payload["notification_type"] == NotificationType.adminNewOrder.rawValue {
            return true
        }
        return false
    }

    public var orderId: String? {
        let value = payload["orderId"] ?? payload["order_id"]
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    public var adminDeepLink: URL? {
        if let deepLink = payload["deepLink"] ?? payload["deep_link"], let url = URL(string: deepLink) {
            return url
        }
        if let orderId {
            return URL(string: "reflex-admin://orders/\(orderId)")
        }
        return URL(string: "reflex-admin://orders")
    }
}

// MARK: - Firebase DTOs

public struct NotificationPreferencesDTO: Codable, Sendable {
    public let id: String?
    public let userId: String
    public let orderUpdates: Bool
    public let promotions: Bool
    public let newArrivals: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case orderUpdates = "order_updates"
        case promotions
        case newArrivals = "new_arrivals"
    }

    public init(userId: String, preferences: NotificationPreferences) {
        self.id = nil
        self.userId = userId
        self.orderUpdates = preferences.orderUpdates
        self.promotions = preferences.promotions
        self.newArrivals = preferences.newArrivals
    }

    public func toPreferences() -> NotificationPreferences {
        NotificationPreferences(
            orderUpdates: orderUpdates,
            promotions: promotions,
            newArrivals: newArrivals
        )
    }
}

// MARK: - Realtime Order Change Payload

public struct OrderChangePayload: Codable, Sendable {
    public let id: String
    public let status: String
    public let userId: String?
    public let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, status
        case userId = "user_id"
        case updatedAt = "updated_at"
    }
}
