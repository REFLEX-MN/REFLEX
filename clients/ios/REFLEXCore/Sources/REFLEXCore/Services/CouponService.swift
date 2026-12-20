import Foundation

/// Coupon cards, claims and cart quotes. Every call degrades quietly: a
/// backend without the coupon routes leaves `coupons` empty and quotes nil,
/// so the coupon UI stays hidden.
@Observable
@MainActor
public final class CouponService {
    public static let shared = CouponService()

    /// Live coupons for the current viewer (claim status filled when signed in).
    public private(set) var coupons: [Coupon] = []

    private let apiClient: APIClientProtocol
    private let userIdProvider: @Sendable () -> String?
    private var loadedAt: Date?
    private var loadedForUserId: String??
    private var inFlight: Task<Void, Never>?
    /// Whose list the in-flight request loads (nil = signed out).
    private var inFlightUserId: String?

    public init(
        apiClient: APIClientProtocol = APIClient.shared,
        userIdProvider: @escaping @Sendable () -> String? = { FirebaseConfig.currentUserId }
    ) {
        self.apiClient = apiClient
        self.userIdProvider = userIdProvider
    }

    /// Coupons worth showing right now (claimed or still claimable): money
    /// off from smallest to largest, then free delivery, like the mock.
    public var offeredCoupons: [Coupon] {
        let now = Date()
        return coupons
            .filter { $0.isOffered(at: now) }
            .sorted { ($0.type == .freeDelivery ? 1 : 0, $0.amount) < ($1.type == .freeDelivery ? 1 : 0, $1.amount) }
    }

    /// Loads `GET /v1/coupons`. Skips the call when the list is under a minute
    /// old for the same viewer. Failures keep an empty list.
    public func refresh(force: Bool = false) async {
        if let inFlight {
            let joinedUserId = inFlightUserId
            await inFlight.value
            // A sign-in during that call makes its list someone else's (it is
            // dropped), so load the current viewer's list now.
            if joinedUserId != signedInUserId { await refresh(force: true) }
            return
        }
        let userId = signedInUserId
        if !force, let loadedAt, loadedForUserId == .some(userId),
           Date().timeIntervalSince(loadedAt) < 60 {
            return
        }
        let task = Task { @MainActor in
            defer { self.inFlight = nil }
            do {
                let list: [LossyCoupon] = try await self.apiClient.request(
                    "/v1/coupons",
                    method: .get,
                    body: nil,
                    requiresAuth: userId != nil,
                    requiresAppCheck: false,
                    idempotencyKey: nil,
                    queryItems: nil
                )
                // A sign-in change during the call makes this list stale.
                guard self.signedInUserId == userId else { return }
                self.coupons = list.compactMap(\.coupon)
                self.loadedAt = Date()
                self.loadedForUserId = .some(userId)
            } catch {
                if self.loadedForUserId != .some(userId) { self.coupons = [] }
            }
        }
        inFlight = task
        inFlightUserId = userId
        await task.value
    }

    /// `POST /v1/coupons/:id/claim`. Throws `BackendAPIError.unauthenticated`
    /// when signed out so the caller can open sign-in, and `CancellationError`
    /// when the customer changed during the call (the result is not theirs).
    @discardableResult
    public func claim(_ coupon: Coupon) async throws -> Coupon {
        guard let userId = signedInUserId else { throw BackendAPIError.unauthenticated }
        let claimed: Coupon = try await apiClient.request(
            "/v1/coupons/\(coupon.id)/claim",
            method: .post,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        guard signedInUserId == userId else { throw CancellationError() }
        if let index = coupons.firstIndex(where: { $0.id == claimed.id }) {
            coupons[index] = claimed
        } else {
            coupons.append(claimed)
        }
        return claimed
    }

    /// Prices a cart with coupons (`POST /v1/orders/quote`). Returns nil when
    /// signed out, the route is missing, or the call fails.
    public func quote(
        items: [QPayCheckoutItemRequest],
        deliveryOption: String,
        couponIds: [String]? = nil
    ) async -> OrderQuote? {
        guard signedInUserId != nil, !items.isEmpty else { return nil }
        return try? await apiClient.request(
            "/v1/orders/quote",
            method: .post,
            body: OrderQuoteRequest(items: items, deliveryOption: deliveryOption, couponIds: couponIds),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
    }

    /// The coupon code behind a backend error, if it is one.
    public nonisolated static func errorCode(from error: Error) -> CouponErrorCode? {
        guard case let BackendAPIError.server(_, response) = error else { return nil }
        return CouponErrorCode(rawValue: response.code)
    }

    private var signedInUserId: String? {
        userIdProvider().flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Drops a coupon this app version cannot read (say, a new type) instead of
/// failing the whole list.
private struct LossyCoupon: Decodable, Sendable {
    let coupon: Coupon?

    init(from decoder: Decoder) throws {
        coupon = try? Coupon(from: decoder)
    }
}
