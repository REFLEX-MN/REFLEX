import Foundation

/// Admin calls for manual sales (sales made outside the app) and for the
/// per-worker "record sales" switch. Stateless; the admin app's store holds
/// the list.
public struct ManualSaleService: Sendable {
    private let apiClient: APIClientProtocol

    public init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    /// Newest first. The backend caps `limit` at 500.
    public func fetchSales(limit: Int = 200) async throws -> [ManualSale] {
        try await apiClient.request(
            "/v1/admin/manual-sales",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: [URLQueryItem(name: "limit", value: String(limit))]
        )
    }

    /// Saves the sale and takes its items out of stock. Pass the same
    /// `idempotencyKey` when retrying one save, so a retry never sells twice.
    public func recordSale(_ input: ManualSaleInput, idempotencyKey: String) async throws -> ManualSale {
        try await apiClient.request(
            "/v1/admin/manual-sales",
            method: .post,
            body: input,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: idempotencyKey,
            queryItems: nil
        )
    }

    /// Admin only: undoes a wrong entry and puts its stock back.
    public func voidSale(id: String) async throws -> ManualSale {
        try await apiClient.request(
            "/v1/admin/manual-sales/\(id)/void",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    /// Admin only: turns "record sales" on or off for one worker.
    public func setSalesAccess(userId: String, canRecordSales: Bool) async throws {
        let _: SalesAccessResponse = try await apiClient.request(
            "/v1/admin/users/\(userId)/sales-access",
            method: .patch,
            body: SalesAccessMutation(canRecordSales: canRecordSales),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }
}

public struct SalesSheetSyncResult: Decodable, Sendable {
    public let spreadsheetId: String
    public let saleRows: Int
    public let stockRows: Int
}

extension ManualSaleService {
    /// Admin only: runs the nightly Google Sheet export now.
    public func syncSalesSheet() async throws -> SalesSheetSyncResult {
        try await apiClient.request(
            "/v1/admin/maintenance/sync-sales-sheet",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
    }
}

private struct SalesAccessMutation: Encodable, Sendable {
    let canRecordSales: Bool
}

private struct SalesAccessResponse: Decodable, Sendable {
    let ok: Bool
}
