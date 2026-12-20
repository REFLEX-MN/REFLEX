import Foundation

public struct AdminAllowlistEntry: Identifiable, Hashable, Sendable {
    public let phone: String
    public let role: AllowlistRole
    public let addedByUid: String?
    public let addedByPhone: String?
    public let addedAt: Date
    public let updatedAt: Date

    public var id: String { phone }

    public init(
        phone: String,
        role: AllowlistRole,
        addedByUid: String?,
        addedByPhone: String?,
        addedAt: Date,
        updatedAt: Date
    ) {
        self.phone = phone
        self.role = role
        self.addedByUid = addedByUid
        self.addedByPhone = addedByPhone
        self.addedAt = addedAt
        self.updatedAt = updatedAt
    }
}

public enum AllowlistRole: String, CaseIterable, Sendable {
    case staff
    case admin

    public var displayName: String {
        switch self {
        case .admin: return "Админ"
        case .staff: return "Ажилтан"
        }
    }

    public var asUserRole: UserRole {
        switch self {
        case .admin: return .admin
        case .staff: return .staff
        }
    }
}
