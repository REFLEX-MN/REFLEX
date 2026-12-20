import Foundation

/// A stock alert the backend has fired: the requested size restocked while
/// the alert was armed. Surfaced on home as the "Ирлээ" card.
public struct TriggeredStockAlert: Equatable, Sendable {
    public let productId: String
    public let size: String
    public let triggeredAt: Date?

    public init(productId: String, size: String, triggeredAt: Date?) {
        self.productId = productId
        self.size = size
        self.triggeredAt = triggeredAt
    }
}

/// Back-in-stock alerts (v2). One alert per user/product/size; the backend
/// pushes an order-updates style notification when the size restocks.
/// `productId` is always the backend string id (`Product.sourceId`).
@Observable
public final class StockAlertService {
    public static let shared = StockAlertService()

    /// Armed (status "active") alerts for the signed-in user, keyed "productId|size".
    public private(set) var activeAlertKeys: Set<String> = []
    /// Recently fired alerts (status "triggered"), most recent first.
    public private(set) var triggeredAlerts: [TriggeredStockAlert] = []
    public var isLoading = false

    private let apiClient: APIClientProtocol
    private var hasHydrated = false

    public init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    public func hasAlert(productId: String, size: String) -> Bool {
        activeAlertKeys.contains(Self.key(productId: productId, size: size))
    }

    /// GET /v1/stock-alerts — hydrates the caller's armed and recently
    /// triggered alerts. Cached after the first success; pass `force` to refetch.
    @MainActor
    public func hydrate(force: Bool = false) async {
        if hasHydrated && !force { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let response: [StockAlertDTO] = try await apiClient.request(
                "/v1/stock-alerts",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            // Missing status (older backend) reads as "active".
            activeAlertKeys = Set(
                response
                    .filter { ($0.status ?? "active") == "active" }
                    .map { Self.key(productId: $0.productId, size: $0.size) }
            )
            triggeredAlerts = response
                .filter { $0.status == "triggered" }
                .map {
                    TriggeredStockAlert(
                        productId: $0.productId,
                        size: $0.size,
                        triggeredAt: $0.triggeredAt.flatMap(BackendDateParser.lenientDate(from:))
                    )
                }
                .sorted { ($0.triggeredAt ?? .distantPast) > ($1.triggeredAt ?? .distantPast) }
            hasHydrated = true
        } catch {
            // Keep whatever we already had; the toggle mutations still work.
        }
    }

    /// POST /v1/stock-alerts { productId, size } — re-subscribing re-arms a
    /// triggered alert, so it also leaves the triggered list.
    @MainActor
    public func addAlert(productId: String, size: String) async throws {
        let _: EmptyResponse = try await apiClient.request(
            "/v1/stock-alerts",
            method: .post,
            body: StockAlertRequest(productId: productId, size: size),
            requiresAuth: true,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil
        )
        activeAlertKeys.insert(Self.key(productId: productId, size: size))
        triggeredAlerts.removeAll { $0.productId == productId && $0.size == size }
    }

    /// DELETE /v1/stock-alerts { productId, size }
    @MainActor
    public func removeAlert(productId: String, size: String) async throws {
        let _: EmptyResponse = try await apiClient.request(
            "/v1/stock-alerts",
            method: .delete,
            body: StockAlertRequest(productId: productId, size: size),
            requiresAuth: true,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil
        )
        activeAlertKeys.remove(Self.key(productId: productId, size: size))
        triggeredAlerts.removeAll { $0.productId == productId && $0.size == size }
    }

    /// Drop user-scoped state on sign-out.
    @MainActor
    public func reset() {
        activeAlertKeys = []
        triggeredAlerts = []
        hasHydrated = false
    }

    private static func key(productId: String, size: String) -> String {
        "\(productId)|\(size)"
    }
}

private struct StockAlertRequest: Encodable, Sendable {
    let productId: String
    let size: String
}

/// Wire shape of GET /v1/stock-alerts entries. `status`/`triggeredAt` are
/// optional so payloads from before the triggered-alert contract still decode;
/// `triggeredAt` stays a raw string so one bad date cannot fail the list.
private struct StockAlertDTO: Decodable, Sendable {
    let productId: String
    let size: String
    let status: String?
    let triggeredAt: String?
}
