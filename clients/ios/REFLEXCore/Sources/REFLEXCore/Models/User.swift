import Foundation

public struct User: Identifiable, Hashable {
    public let id: String  // Firebase Auth UID
    public let phone: String?
    public let email: String?
    public let fullName: String?
    public let role: UserRole
    public let createdAt: Date
    /// Admin app only: may this person record manual sales. Admins always
    /// can; a worker only when an admin turned it on.
    public let canRecordSales: Bool

    public init(id: String, phone: String? = nil, email: String? = nil, fullName: String? = nil, role: UserRole, createdAt: Date, canRecordSales: Bool = false) {
        self.id = id
        self.phone = phone
        self.email = email
        self.fullName = fullName
        self.role = role
        self.createdAt = createdAt
        self.canRecordSales = canRecordSales || role == .admin
    }

    public var isAdmin: Bool {
        role == .admin
    }

    public var hasAdminAppAccess: Bool {
        role.hasAdminAppAccess
    }

    public var displayName: String {
        fullName ?? phone ?? email ?? "Хэрэглэгч"
    }
}

public enum UserRole: String, CaseIterable {
    case customer
    case staff
    case admin

    public var hasAdminAppAccess: Bool {
        self == .admin || self == .staff
    }

    public var hasFullAdminAccess: Bool {
        self == .admin
    }

    public var canManagePayments: Bool {
        self == .admin
    }

    /// Workers (staff) and admins run the catalog and the home screen:
    /// deleting products, categories, campaigns, home sections and the cover.
    /// Must match CATALOG_ROLES in backend/functions/src/routes.ts.
    public var canManageCatalog: Bool {
        self == .admin || self == .staff
    }

    public var displayName: String {
        switch self {
        case .admin: return "Админ"
        case .staff: return "Ажилтан"
        case .customer: return "Хэрэглэгч"
        }
    }
}

public struct Address: Identifiable, Hashable, Codable {
    public let id: String
    public let userId: String
    public let fullName: String
    public let phone: String
    public let city: String
    public let district: String
    public let districtId: Int?
    public let khoroo: String
    public let horooId: Int?
    public let building: String
    public let apartment: String
    public let addressLine: String
    public let isDefault: Bool

    public init(
        id: String,
        userId: String,
        fullName: String,
        phone: String,
        city: String,
        district: String,
        districtId: Int? = nil,
        khoroo: String = "",
        horooId: Int? = nil,
        building: String = "",
        apartment: String = "",
        addressLine: String = "",
        isDefault: Bool
    ) {
        self.id = id
        self.userId = userId
        self.fullName = fullName
        self.phone = phone
        self.city = city
        self.district = district
        self.districtId = districtId
        self.khoroo = khoroo
        self.horooId = horooId
        self.building = building.isEmpty ? addressLine : building
        self.apartment = apartment
        let normalizedLine = addressLine.isEmpty
            ? [building, apartment].filter { !$0.isEmpty }.joined(separator: ", ")
            : addressLine
        self.addressLine = normalizedLine
        self.isDefault = isDefault
    }

    public var formattedAddress: String {
        [city, district, khoroo, building, apartment]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}
