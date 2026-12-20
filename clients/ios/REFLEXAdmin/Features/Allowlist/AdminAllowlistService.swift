import Foundation
import REFLEXCore

protocol AdminAllowlistServicing: Sendable {
    func fetchEntries() async throws -> [AdminAllowlistEntry]
    func upsert(phone: String, role: AllowlistRole) async throws -> AdminAllowlistEntry
    func revoke(phone: String) async throws
}

struct LiveAdminAllowlistService: AdminAllowlistServicing, @unchecked Sendable {
    private let service: AdminService

    init(service: AdminService = .shared) {
        self.service = service
    }

    func fetchEntries() async throws -> [AdminAllowlistEntry] {
        try await service.fetchAdminAllowlist()
    }

    func upsert(phone: String, role: AllowlistRole) async throws -> AdminAllowlistEntry {
        try await service.upsertAdminAllowlistEntry(phone: phone, role: role)
    }

    func revoke(phone: String) async throws {
        try await service.revokeAdminAllowlistEntry(phone: phone)
    }
}
