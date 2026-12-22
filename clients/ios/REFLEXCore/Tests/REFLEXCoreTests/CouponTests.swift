import XCTest
@testable import REFLEXCore

final class CouponTests: XCTestCase {
    func testCouponDecodesFullPayload() throws {
        let json = """
        {"id":"c1","title":"5,000₮ off","type":"amount_off","amount":5000,"minSubtotal":50000,
         "startsAt":"2026-11-01T00:00:00.000Z","endsAt":"2026-12-01T00:00:00Z",
         "claimStatus":"claimed","soldOut":false}
        """
        let coupon = try JSONDecoder.backendDecoder.decode(Coupon.self, from: Data(json.utf8))
        XCTAssertEqual(coupon.type, .amountOff)
        XCTAssertEqual(coupon.amount, 5000)
        XCTAssertEqual(coupon.claimStatus, .claimed)
        XCTAssertNotNil(coupon.startsAt)
        XCTAssertEqual(coupon.headline, "-5,000₮")
        XCTAssertEqual(coupon.condition, "50,000₮-с дээш")
    }

    func testCouponDecodesWithoutOptionalFields() throws {
        let json = #"{"id":"c2","title":"Free delivery","type":"free_delivery"}"#
        let coupon = try JSONDecoder.backendDecoder.decode(Coupon.self, from: Data(json.utf8))
        XCTAssertEqual(coupon.amount, 0)
        XCTAssertEqual(coupon.minSubtotal, 0)
        XCTAssertEqual(coupon.claimStatus, .none)
        XCTAssertFalse(coupon.soldOut)
        XCTAssertNil(coupon.endsAt)
        XCTAssertEqual(coupon.headline, "Үнэгүй")
        XCTAssertEqual(coupon.condition, "хүргэлт")
        XCTAssertTrue(coupon.canClaim)
    }

    func testCouponListDropsUnknownTypes() async throws {
        let client = CouponMockAPIClient(responses: ["/v1/coupons": """
        [{"id":"c1","title":"A","type":"amount_off","amount":5000,"minSubtotal":50000},
         {"id":"c9","title":"Points","type":"points_x2"}]
        """])
        let service = await CouponService(apiClient: client, userIdProvider: { nil })
        await service.refresh()
        let ids = await service.coupons.map(\.id)
        XCTAssertEqual(ids, ["c1"])
    }

    func testMissingCouponRouteLeavesListEmpty() async {
        let client = CouponMockAPIClient(responses: [:])
        let service = await CouponService(apiClient: client, userIdProvider: { "customer-1" })
        await service.refresh()
        let coupons = await service.coupons
        let quote = await service.quote(items: [Self.item], deliveryOption: "delivery")
        XCTAssertTrue(coupons.isEmpty)
        XCTAssertNil(quote)
    }

    func testSignedOutClaimNeedsSignIn() async {
        let service = await CouponService(apiClient: CouponMockAPIClient(responses: [:]), userIdProvider: { nil })
        do {
            _ = try await service.claim(Coupon(id: "c1", title: "A", type: .amountOff, amount: 5000, minSubtotal: 50000))
            XCTFail("Signed-out claim must fail")
        } catch BackendAPIError.unauthenticated {} catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQuoteSendsCouponIdsAndDecodesDiscount() async throws {
        let client = CouponMockAPIClient(responses: ["/v1/orders/quote": """
        {"subtotal":120000,"deliveryFee":0,"discount":5000,"total":115000,
         "appliedCoupons":[{"couponId":"c1","type":"amount_off","title":"A","amount":5000},
                           {"couponId":"c2","type":"free_delivery","title":"B","amount":6000}]}
        """])
        let service = await CouponService(apiClient: client, userIdProvider: { "customer-1" })
        let quote = await service.quote(items: [Self.item], deliveryOption: "delivery", couponIds: ["c1", "c2"])
        XCTAssertEqual(quote?.discount, 5000)
        XCTAssertEqual(quote?.couponIds, ["c1", "c2"])
        XCTAssertEqual(quote?.waivedDelivery, 6000)
        let bodies = await client.bodies
        let body = try XCTUnwrap(bodies["/v1/orders/quote"])
        let sent = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        XCTAssertEqual(sent?["couponIds"] as? [String], ["c1", "c2"])
        XCTAssertEqual(sent?["deliveryOption"] as? String, "delivery")
    }

    func testQuoteWithoutCouponIdsLeavesTheKeyOut() throws {
        let data = try JSONEncoder().encode(OrderQuoteRequest(items: [Self.item], deliveryOption: "pickup"))
        let sent = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertNil(sent?["couponIds"])
    }

    func testQuoteDecodesWithoutDiscountFields() throws {
        let json = #"{"subtotal":120000,"deliveryFee":6000,"total":126000}"#
        let quote = try JSONDecoder.backendDecoder.decode(OrderQuote.self, from: Data(json.utf8))
        XCTAssertEqual(quote.discount, 0)
        XCTAssertTrue(quote.appliedCoupons.isEmpty)
    }

    func testBestOfferPicksBiggestReachableAmount() {
        let coupons = [
            Coupon(id: "small", title: "S", type: .amountOff, amount: 5000, minSubtotal: 50000),
            Coupon(id: "big", title: "B", type: .amountOff, amount: 15000, minSubtotal: 150000),
            Coupon(id: "used", title: "U", type: .amountOff, amount: 9000, minSubtotal: 10000, claimStatus: .used),
            Coupon(id: "gone", title: "G", type: .amountOff, amount: 8000, minSubtotal: 10000, soldOut: true),
            Coupon(id: "ship", title: "F", type: .freeDelivery),
        ]
        XCTAssertEqual(coupons.bestOffer(forPrice: 120000)?.id, "small")
        XCTAssertEqual(coupons.bestOffer(forPrice: 200000)?.id, "big")
        XCTAssertEqual(coupons.bestOffer(forPrice: 20000)?.id, "ship")
    }

    func testEveryCouponErrorCodeMapsToItsCheckoutError() {
        let codes = [
            "coupon_changed", "coupon_in_use", "coupon_min_subtotal", "coupon_sold_out", "coupon_not_active",
            "coupon_used", "coupon_not_claimed", "coupon_not_applicable", "coupon_combo_invalid",
        ]
        for code in codes {
            let mapped = QPayErrorMapper.map(Self.serverError(code), fallback: .invoiceCreationFailed(nil))
            guard case .coupon(let couponCode) = mapped else {
                return XCTFail("\(code) mapped to \(mapped)")
            }
            XCTAssertEqual(couponCode.rawValue, code)
            XCTAssertFalse(couponCode.message.isEmpty)
            XCTAssertFalse(couponCode.message.contains("—"))
            XCTAssertEqual(CouponService.errorCode(from: Self.serverError(code)), couponCode)
        }
    }

    func testEarlierOrderCodesMap() {
        let paid = QPayErrorMapper.map(Self.serverError("earlier_order_paid", details: ["orderId": "order-a"]), fallback: .invalidResponse)
        guard case .earlierOrderPaid(let orderId) = paid else { return XCTFail("Got \(paid)") }
        XCTAssertEqual(orderId, "order-a")

        let noOrder = QPayErrorMapper.map(Self.serverError("earlier_order_paid"), fallback: .invalidResponse)
        guard case .paymentCheckFailed = noOrder else { return XCTFail("Got \(noOrder)") }

        for code in ["earlier_order_unresolved", "checkout_in_progress"] {
            let mapped = QPayErrorMapper.map(Self.serverError(code), fallback: .invalidResponse)
            guard case .checkoutBusy = mapped else { return XCTFail("\(code) mapped to \(mapped)") }
        }
    }

    // Review finding 1: a quote still loading must never read as "no coupons".
    func testCheckoutWaitsForTheQuoteOfThisExactCart() {
        let quote = OrderQuote(subtotal: 120000, deliveryFee: 0, discount: 5000, total: 115000, appliedCoupons: [
            AppliedCoupon(couponId: "c1", type: .amountOff, title: "A", amount: 5000),
        ])
        let none: CartQuote? = nil
        XCTAssertNil(none.couponIds(for: "cart-a"), "No quote yet means pay waits")
        XCTAssertNil(Optional(CartQuote(key: "cart-a", quote: quote)).couponIds(for: "cart-b"), "Another cart's quote means pay waits")
        XCTAssertNil(Optional(CartQuote(key: "cart-a", quote: quote)).quote(for: "cart-b"))
        XCTAssertEqual(Optional(CartQuote(key: "cart-a", quote: quote)).couponIds(for: "cart-a"), ["c1"])
        XCTAssertNil(Optional(CartQuote(key: "cart-a", quote: nil)).couponIds(for: "cart-a"), "A failed quote must block payment")
        let fullPrice = OrderQuote(subtotal: 120000, deliveryFee: 0, discount: 0, total: 120000, appliedCoupons: [])
        XCTAssertEqual(Optional(CartQuote(key: "cart-a", quote: fullPrice)).couponIds(for: "cart-a"), [])
    }

    // Review finding 3: signing in while a signed-out refresh is running.
    @MainActor
    func testRefreshJoinedAcrossSignInLoadsTheSignedInList() async {
        let viewer = CouponTestViewer(nil)
        let client = CouponMockAPIClient(responses: ["/v1/coupons": """
        [{"id":"c1","title":"A","type":"amount_off","amount":5000,"minSubtotal":50000,"claimStatus":"claimed"}]
        """], holdFirst: "/v1/coupons")
        let service = CouponService(apiClient: client, userIdProvider: { viewer.id })

        let signedOut = Task { await service.refresh() }
        await client.waitForHeldCall()
        viewer.id = "customer-1"
        let signedIn = Task { await service.refresh() }
        for _ in 0..<5 { await Task.yield() }
        await client.release()
        await signedOut.value
        await signedIn.value

        let calls = await client.calls.map(\.signedIn)
        XCTAssertEqual(calls, [false, true])
        XCTAssertEqual(service.coupons.first?.claimStatus, .claimed)
    }

    // Review finding 4: a claim that finishes after the customer switched.
    @MainActor
    func testClaimFinishingAfterAccountSwitchIsDropped() async {
        let viewer = CouponTestViewer("customer-a")
        let client = CouponMockAPIClient(responses: ["/v1/coupons/c1/claim": """
        {"id":"c1","title":"A","type":"amount_off","amount":5000,"minSubtotal":50000,"claimStatus":"claimed"}
        """], holdFirst: "/v1/coupons/c1/claim")
        let service = CouponService(apiClient: client, userIdProvider: { viewer.id })
        let coupon = Coupon(id: "c1", title: "A", type: .amountOff, amount: 5000, minSubtotal: 50000)

        let claim = Task { try await service.claim(coupon) }
        await client.waitForHeldCall()
        viewer.id = "customer-b"
        await client.release()
        do {
            _ = try await claim.value
            XCTFail("A claim for the previous customer must not land")
        } catch is CancellationError {} catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(service.coupons.isEmpty)
    }

    // MARK: - Helpers

    private static let item = QPayCheckoutItemRequest(productId: "dress", size: "M", quantity: 1, color: "Хар")

    private static func serverError(_ code: String, details: [String: String]? = nil) -> BackendAPIError {
        .server(statusCode: 409, response: BackendErrorResponse(error: "x", code: code, details: details))
    }
}

/// Answers paths from a fixed table; any other path is a 404 like today's backend.
/// `holdFirst` keeps the first call to that path open until `release()`.
private actor CouponMockAPIClient: APIClientProtocol {
    private let responses: [String: String]
    private let holdFirst: String?
    private(set) var bodies: [String: Data] = [:]
    /// Each call as (path, sent signed in).
    private(set) var calls: [(path: String, signedIn: Bool)] = []
    private var held: CheckedContinuation<Void, Never>?
    private var heldStarted: CheckedContinuation<Void, Never>?
    private var didHold = false

    init(responses: [String: String], holdFirst: String? = nil) {
        self.responses = responses
        self.holdFirst = holdFirst
    }

    /// Returns once the held call has started.
    func waitForHeldCall() async {
        if held != nil { return }
        await withCheckedContinuation { heldStarted = $0 }
    }

    func release() {
        held?.resume()
        held = nil
    }

    func request<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String: String]?
    ) async throws -> Response {
        if let body { bodies[path] = try JSONEncoder().encode(body) }
        calls.append((path, requiresAuth))
        if path == holdFirst, !didHold {
            didHold = true
            await withCheckedContinuation { continuation in
                held = continuation
                heldStarted?.resume()
                heldStarted = nil
            }
        }
        guard let json = responses[path] else {
            throw BackendAPIError.server(
                statusCode: 404,
                response: BackendErrorResponse(error: "Not found", code: "not_found", details: nil)
            )
        }
        return try JSONDecoder.backendDecoder.decode(Response.self, from: Data(json.utf8))
    }
}

/// The signed-in customer, switchable mid-test.
private final class CouponTestViewer: @unchecked Sendable {
    private let lock = NSLock()
    private var storedId: String?

    init(_ id: String?) {
        storedId = id
    }

    var id: String? {
        get { lock.withLock { storedId } }
        set { lock.withLock { storedId = newValue } }
    }
}
