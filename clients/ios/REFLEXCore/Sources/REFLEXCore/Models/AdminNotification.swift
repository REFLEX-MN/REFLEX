import Foundation

public struct AdminNotificationInput: Sendable, Equatable {
    public let userId: String?
    public let sendToAll: Bool
    public let type: NotificationType
    public let title: String
    public let body: String
    public let payload: [String: String]

    public init(
        userId: String? = nil,
        sendToAll: Bool = false,
        type: NotificationType = .system,
        title: String,
        body: String,
        payload: [String: String] = [:]
    ) {
        self.userId = userId
        self.sendToAll = sendToAll
        self.type = type
        self.title = title
        self.body = body
        self.payload = payload
    }
}

public struct NotificationRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let userId: String
    public let type: NotificationType
    public let title: String
    public let body: String
    public let payload: [String: String]
    public let isRead: Bool
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId
        case type
        case title
        case body
        case payload
        case isRead
        case createdAt
    }

    public init(
        id: String,
        userId: String,
        type: NotificationType,
        title: String,
        body: String,
        payload: [String: String] = [:],
        isRead: Bool,
        createdAt: Date
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.title = title
        self.body = body
        self.payload = payload
        self.isRead = isRead
        self.createdAt = createdAt
    }
}

public struct AdminNotificationDispatchResult: Codable, Equatable, Sendable {
    public let notification: NotificationRecord
    public let successCount: Int
    public let failureCount: Int
    public let skippedByPreference: Bool?
    public let recipientCount: Int?
    public let skippedByPreferenceCount: Int?

    enum CodingKeys: String, CodingKey {
        case notification
        case successCount
        case failureCount
        case skippedByPreference
        case recipientCount
        case skippedByPreferenceCount
    }

    public init(
        notification: NotificationRecord,
        successCount: Int,
        failureCount: Int,
        skippedByPreference: Bool? = nil,
        recipientCount: Int? = nil,
        skippedByPreferenceCount: Int? = nil
    ) {
        self.notification = notification
        self.successCount = successCount
        self.failureCount = failureCount
        self.skippedByPreference = skippedByPreference
        self.recipientCount = recipientCount
        self.skippedByPreferenceCount = skippedByPreferenceCount
    }
}
