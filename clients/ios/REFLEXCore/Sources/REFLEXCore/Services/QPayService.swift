import Foundation

public enum QPayCheckoutResult {
    case payment(QPayCheckoutSession)
    case paid(Order)
}

@Observable
public final class QPayService: @unchecked Sendable {
    public static let shared = QPayService()

    static let initialPollIntervalNanoseconds: UInt64 = 1_000_000_000
    static let maximumPollIntervalNanoseconds: UInt64 = 3_000_000_000

    public var isLoading = false
    public var error: QPayError?
    public var currentInvoice: QPayInvoice?

    private let apiClient: APIClientProtocol
    private let userIdProvider: @Sendable () -> String?
    private let checkoutDefaults: UserDefaults
    @MainActor private var checkoutInFlight = false

    public init(
        apiClient: APIClientProtocol = APIClient.shared,
        userIdProvider: @escaping @Sendable () -> String? = { FirebaseConfig.currentUserId },
        checkoutDefaults: UserDefaults = .standard
    ) {
        self.apiClient = apiClient
        self.userIdProvider = userIdProvider
        self.checkoutDefaults = checkoutDefaults
    }

    @MainActor
    public func createCheckoutSession(
        items: [QPayCheckoutItemRequest],
        deliveryOption: String,
        deliveryAddress: String,
        structuredDelivery: StructuredDeliveryAddress?,
        notes: String?,
        clearCartOnSuccess: Bool = true,
        cartItems: [CartItem]? = nil,
        couponIds: [String] = []
    ) async throws -> QPayCheckoutResult {
        guard !checkoutInFlight else { throw QPayError.invalidRequest }
        guard let userId = userIdProvider(), !userId.isEmpty else { throw QPayError.authenticationFailed }
        checkoutInFlight = true
        isLoading = true
        error = nil

        defer {
            checkoutInFlight = false
            isLoading = false
        }

        let option = normalizedDeliveryOption(deliveryOption)
        let request = BackendQPayCheckoutRequestDTO(
            items: items.map {
                BackendQPayCheckoutItemDTO(
                    productId: $0.productId,
                    size: $0.size,
                    quantity: $0.quantity,
                    color: $0.color
                )
            },
            deliveryOption: option,
            deliveryAddress: option == "delivery" ? makeAddress(deliveryAddress, structuredDelivery: structuredDelivery) : nil,
            notes: normalizeNotes(notes),
            // Left out when empty, so a coupon-free checkout sends the same
            // body (and keeps the same saved attempt key) as before coupons.
            couponIds: couponIds.isEmpty ? nil : couponIds
        )

        let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
        var submissionKey: String?
        do {
            // A paid order needs completion, never another checkout submission.
            // Its original cached invoice may already have expired.
            if let recovered = try await recoverPaidCheckout(userId: userId) {
                return recovered
            }

            // A changed draft must not orphan an earlier invoice that may be paid.
            if let replacedOrderId = try attempts.orderReplaced(userId: userId, request: request),
               let recovered = try await settleReplacedOrder(replacedOrderId, userId: userId) {
                return recovered
            }

            var attempt = try attempts.key(userId: userId, request: request, clearCartOnSuccess: clearCartOnSuccess, cartItems: cartItems)
            submissionKey = attempt.value
            var response = try await submitCheckout(request, key: attempt.value)
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            try attempts.recordOrder(response.id, key: attempt.value)

            // A cached invoice's expiry cannot tell us whether payment arrived
            // while the app was closed. Verify the original order first.
            if attempt.reused, response.isClosedCheckout {
                // A status observer may have confirmed payment while this reply was in flight.
                if let recovered = try await recoverPaidCheckout(userId: userId) {
                    return recovered
                }
                response = try await getCheckoutStatus(orderId: response.id, userId: userId)
                guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
                if let recovered = try await recoverPaidCheckout(userId: userId) {
                    return recovered
                }
                // A paid status must finish through the saved recovery and order fetch.
                guard response.paymentStatus != .paid else { throw QPayError.paymentCheckFailed }

                if response.status == .cancelled || [.expired, .failed, .refunded].contains(response.paymentStatus) {
                    attempts.discard(key: attempt.value)
                    attempt = try attempts.key(userId: userId, request: request, clearCartOnSuccess: clearCartOnSuccess, cartItems: cartItems)
                    submissionKey = attempt.value
                    response = try await submitCheckout(request, key: attempt.value)
                    guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
                    try attempts.recordOrder(response.id, key: attempt.value)
                } else {
                    // Resume an authoritative live invoice without another checkout POST.
                    guard [.pending, .awaitingPayment].contains(response.paymentStatus),
                          let session = response.paymentSession,
                          session.status == PaymentStatus.awaitingPayment.rawValue,
                          let invoiceId = session.invoiceId, !invoiceId.isEmpty,
                          let expiresAt = session.expiresAt, expiresAt > Date() else {
                        throw QPayError.paymentCheckFailed
                    }
                }
            }

            try checkForCancelledPayment(response, userId: userId)
            if response.paymentStatus == .paid {
                try attempts.recordPaid(orderId: response.id, userId: userId)
                return .paid(response.toOrder())
            }
            guard let session = response.paymentSession else {
                throw QPayError.invalidResponse
            }

            let invoice = session.toInvoice()
            await MainActor.run {
                currentInvoice = invoice
            }

            return .payment(QPayCheckoutSession(
                orderId: response.id,
                subtotal: Decimal(response.subtotal),
                deliveryFee: Decimal(response.deliveryFee),
                total: Decimal(response.total),
                invoice: invoice
            ))
        } catch let qpayError as QPayError {
            await MainActor.run { self.error = qpayError }
            throw qpayError
        } catch {
            if let backendError = error as? BackendAPIError,
               case let .server(statusCode, response) = backendError,
               statusCode == 409, response.code == "checkout_recovery_required",
               let submissionKey {
                attempts.discard(key: submissionKey)
            }
            let mapped = QPayErrorMapper.map(error, fallback: .invoiceCreationFailed(nil))
            await MainActor.run { self.error = mapped }
            throw mapped
        }
    }

    /// A late payment after stock was released goes to refund review. Clear
    /// the attempt, never the cart, even if the payment was already recorded.
    @MainActor
    private func checkForCancelledPayment(_ response: BackendQPayOrderDTO, userId: String) throws {
        guard response.status == .cancelled, response.paymentStatus == .paid else { return }
        CheckoutAttemptStore(defaults: checkoutDefaults).completeRefunded(orderId: response.id, userId: userId)
        currentInvoice = nil
        throw QPayError.refundPending(orderId: response.id)
    }

    /// Check an existing payment without ever creating or replacing an
    /// invoice. This also works if the new cart cannot be priced.
    @MainActor
    public func recoverExistingPayment(customerId: String) async throws -> Order? {
        guard !customerId.isEmpty, userIdProvider() == customerId else { throw QPayError.authenticationFailed }
        let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
        if attempts.paidAttempt(userId: customerId) == nil {
            guard let orderId = attempts.pendingOrderId(userId: customerId) else { return nil }
            _ = try await getCheckoutStatus(orderId: orderId, userId: customerId)
        }
        guard case .paid(let order) = try await recoverPaidCheckout(userId: customerId) else { return nil }
        return order
    }

    @MainActor
    private func recoverPaidCheckout(userId: String) async throws -> QPayCheckoutResult? {
        guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
        guard let paid = CheckoutAttemptStore(defaults: checkoutDefaults).paidAttempt(userId: userId) else { return nil }
        let order = try await getCheckoutOrder(orderId: paid.orderId)
        guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
        if order.paymentStatus == .refunded { return nil }
        guard order.paymentStatus == .paid else { throw QPayError.paymentCheckFailed }
        return .paid(order)
    }

    /// Cancels the earlier order's invoice so it can't be paid next to the new
    /// one. Returns that order when the backend reports it was already paid;
    /// nil when it is cancelled (or never got an invoice) and the new draft may go
    /// ahead. Any unsure answer keeps the earlier attempt and stops the checkout.
    @MainActor
    private func settleReplacedOrder(_ orderId: String, userId: String) async throws -> QPayCheckoutResult? {
        let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
        do {
            if let paid = try await cancelCheckout(orderId: orderId) {
                return .paid(paid)
            }
            return nil
        } catch let BackendAPIError.server(statusCode, response) where statusCode == 409 {
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            guard response.code == "qpay_invoice_missing" else { throw QPayError.paymentCheckFailed }
            attempts.complete(orderId: orderId, userId: userId)
            return nil
        } catch let qpayError as QPayError {
            throw qpayError
        } catch {
            throw QPayError.paymentCheckFailed
        }
    }

    private func submitCheckout(_ request: BackendQPayCheckoutRequestDTO, key: String) async throws -> BackendQPayOrderDTO {
        try await apiClient.request(
            "/v1/orders/checkout/qpay",
            method: .post,
            body: request,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: key,
            queryItems: nil
        )
    }

    @MainActor
    public func getCheckoutStatus(orderId: String) async throws -> QPayCheckoutStatus {
        guard let userId = userIdProvider(), !userId.isEmpty else { throw QPayError.authenticationFailed }
        let response = try await getCheckoutStatus(orderId: orderId, userId: userId)
        guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
        let session = response.paymentSession
        return QPayCheckoutStatus(
            orderId: response.id,
            status: response.status.rawValue,
            paymentStatus: response.paymentStatus.rawValue,
            isPaid: response.paymentStatus == .paid,
            invoiceId: session?.invoiceId ?? "",
            paidAmount: session?.paidAmount.map { Decimal($0) },
            sessionState: session?.status ?? response.paymentStatus.rawValue
        )
    }

    @MainActor
    private func getCheckoutStatus(orderId: String, userId: String) async throws -> BackendQPayOrderDTO {
        guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
        do {
            let response: BackendQPayOrderDTO = try await apiClient.request(
                "/v1/orders/\(orderId)/payment-status",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            guard response.id == orderId else { throw QPayError.invalidResponse }

            try checkForCancelledPayment(response, userId: userId)
            let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
            if response.paymentStatus == .paid {
                try attempts.recordPaid(orderId: orderId, userId: userId)
            } else if response.paymentStatus == .refunded {
                attempts.completeRefunded(orderId: orderId, userId: userId)
            } else if response.paymentStatus == .expired ||
                response.paymentStatus == .failed ||
                response.status == .cancelled {
                attempts.complete(orderId: orderId, userId: userId)
            }
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            return response
        } catch let qpayError as QPayError {
            throw qpayError
        } catch {
            throw QPayErrorMapper.map(error, fallback: .paymentCheckFailed)
        }
    }

    @MainActor
    public func getCheckoutOrder(orderId: String) async throws -> Order {
        guard let userId = userIdProvider(), !userId.isEmpty else { throw QPayError.authenticationFailed }
        let response: BackendQPayOrderDTO = try await apiClient.request(
            "/v1/orders/\(orderId)",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
        guard response.id == orderId else { throw QPayError.invalidResponse }
        try checkForCancelledPayment(response, userId: userId)
        if response.paymentStatus == .refunded {
            CheckoutAttemptStore(defaults: checkoutDefaults).completeRefunded(orderId: orderId, userId: userId)
        }
        return response.toOrder()
    }

    /// Finishes local cart/confirmation work before releasing the paid retry record.
    /// The callback's cart update always uses the saved attempt's source and lines.
    @MainActor
    public func completeCheckout(order: Order, customerId: String, onComplete: (CheckoutCartUpdate) throws -> Void = { _ in }) throws {
        guard userIdProvider() == customerId, !customerId.isEmpty else { throw QPayError.authenticationFailed }
        let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
        guard order.status != .cancelled, order.paymentStatus == .paid,
              let paid = attempts.paidAttempt(userId: customerId), paid.orderId == order.id else {
            throw QPayError.paymentCheckFailed
        }
        try onComplete(CheckoutCartUpdate(
            paidItems: order.items,
            originalLines: paid.cartLines,
            clearCartOnSuccess: paid.clearCartOnSuccess
        ))
        guard userIdProvider() == customerId else { throw QPayError.authenticationFailed }
        _ = attempts.completePaid(orderId: order.id, userId: customerId)
        currentInvoice = nil
    }

    /// Cancellation can race payment in the bank app. Keep the paid attempt
    /// until the caller has reconciled its cart, just as in normal polling.
    @MainActor
    @discardableResult
    public func cancelCheckout(orderId: String) async throws -> Order? {
        guard let userId = userIdProvider(), !userId.isEmpty else { throw QPayError.authenticationFailed }
        let attempts = CheckoutAttemptStore(defaults: checkoutDefaults)
        do {
            let response: BackendQPayOrderDTO = try await apiClient.request(
                "/v1/orders/\(orderId)/cancel",
                method: .post,
                body: Optional<String>.none,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: UUID().uuidString,
                queryItems: nil
            )
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            guard response.id == orderId else { throw QPayError.invalidResponse }
            try checkForCancelledPayment(response, userId: userId)
        } catch BackendAPIError.server(409, let response) where response.code == "order_already_paid" {
            guard userIdProvider() == userId else { throw QPayError.authenticationFailed }
            try attempts.recordPaid(orderId: orderId, userId: userId)
            guard case .paid(let order) = try await recoverPaidCheckout(userId: userId), order.id == orderId else {
                throw QPayError.paymentCheckFailed
            }
            return order
        }
        attempts.complete(orderId: orderId, userId: userId)
        currentInvoice = nil
        return nil
    }

    public func pollCheckoutStatus(orderId: String, expiresAt: Date? = nil) -> AsyncStream<Result<QPayCheckoutStatus, QPayError>> {
        let userId = userIdProvider()
        return AsyncStream { continuation in
            let task = Task {
                let deadline = expiresAt ?? Date().addingTimeInterval(900)
                var pollInterval = Self.initialPollIntervalNanoseconds

                while !Task.isCancelled {
                    guard let userId, !userId.isEmpty, userIdProvider() == userId else {
                        continuation.yield(.failure(.authenticationFailed))
                        continuation.finish()
                        return
                    }
                    // The device clock only schedules a last check. Only the
                    // server can declare the invoice expired.
                    let finalCheck = Date() >= deadline

                    do {
                        let status = try await getCheckoutStatus(orderId: orderId)
                        guard !Task.isCancelled else { break }
                        let terminal = status.isPaid ||
                            status.status == OrderStatus.cancelled.rawValue ||
                            status.paymentStatus == PaymentStatus.failed.rawValue ||
                            status.paymentStatus == PaymentStatus.expired.rawValue ||
                            status.paymentStatus == PaymentStatus.refunded.rawValue
                        if finalCheck && !terminal {
                            continuation.yield(.failure(.paymentCheckFailed))
                        } else {
                            continuation.yield(.success(status))
                        }
                        if terminal { break }
                    } catch let error as QPayError {
                        guard !Task.isCancelled else { break }
                        continuation.yield(.failure(error))
                        switch error {
                        case .authenticationFailed, .refundPending:
                            continuation.finish()
                            return
                        default: break
                        }
                    } catch {
                        continuation.yield(.failure(.networkError(error)))
                    }

                    if finalCheck { break }
                    let remaining = max(0, deadline.timeIntervalSinceNow)
                    let delay = min(remaining, Double(pollInterval) / 1_000_000_000)
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    pollInterval = Self.nextPollInterval(pollInterval)
                }

                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    static func nextPollInterval(_ current: UInt64) -> UInt64 {
        min(
            UInt64((Double(current) * 1.2).rounded()),
            maximumPollIntervalNanoseconds
        )
    }

    private func normalizeNotes(_ notes: String?) -> String? {
        guard let notes else { return nil }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func normalizedDeliveryOption(_ rawValue: String) -> String {
        rawValue.lowercased() == "pickup" ? "pickup" : "delivery"
    }

    private func makeAddress(_ fallback: String, structuredDelivery: StructuredDeliveryAddress?) -> BackendAddressDTO {
        if let structuredDelivery {
            return BackendAddressDTO(
                id: structuredDelivery.deliveryAddress.deterministicUUID.uuidString,
                city: "Улаанбаатар",
                district: structuredDelivery.district,
                districtId: structuredDelivery.districtId,
                khoroo: structuredDelivery.khoroo,
                horooId: structuredDelivery.horooId,
                building: structuredDelivery.building,
                apartment: structuredDelivery.apartment,
                phone: nil,
                notes: nil,
                isDefault: false,
                formatted: structuredDelivery.deliveryAddress
            )
        }

        let components = fallback.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let district = components.dropFirst().first ?? ""
        let khoroo = components.count > 2 ? components[2] : ""
        let building = components.count > 3 ? components[3] : fallback
        let apartment = components.count > 4 ? components[4] : ""
        return BackendAddressDTO(
            id: fallback.deterministicUUID.uuidString,
            city: "Улаанбаатар",
            district: district,
            districtId: nil,
            khoroo: khoroo,
            horooId: nil,
            building: building,
            apartment: apartment,
            phone: nil,
            notes: nil,
            isDefault: false,
            formatted: fallback
        )
    }
}

enum QPayErrorMapper {
    static func map(_ error: Error, fallback: QPayError) -> QPayError {
        if let backendError = error as? BackendAPIError {
            switch backendError {
            case .unauthenticated:
                return .authenticationFailed
            case .transport:
                return .networkError(error)
            case .server(_, let response):
                switch response.code {
                case "qpay_config_missing", "qpay_auth_failed", "qpay_auth_invalid":
                    return .serviceUnavailable
                case "qpay_invoice_failed", "qpay_invoice_invalid":
                    return .invoiceCreationFailed(nil)
                case "qpay_check_failed":
                    return .paymentCheckFailed
                case "invalid_request":
                    return .invalidRequest
                case "service_unavailable":
                    return .serviceUnavailable
                // One open QPay invoice per customer (backend #39).
                case "earlier_order_paid":
                    guard let orderId = response.details?["orderId"], !orderId.isEmpty else {
                        return .paymentCheckFailed
                    }
                    return .earlierOrderPaid(orderId: orderId)
                case "earlier_order_unresolved", "checkout_in_progress":
                    return .checkoutBusy
                default:
                    return CouponErrorCode(rawValue: response.code).map(QPayError.coupon) ?? fallback
                }
            case .invalidResponse:
                return .invalidResponse
            }
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return .networkError(error)
        }
        return fallback
    }
}

public enum QPayError: LocalizedError {
    case notConfigured
    case authenticationFailed
    case invoiceCreationFailed(String?)
    case paymentCheckFailed
    case paymentTimeout
    case refundPending(orderId: String)
    case invalidResponse
    case invalidRequest
    case serviceUnavailable
    case networkError(Error)
    /// A coupon on the checkout was refused. Re-quote before retrying.
    case coupon(CouponErrorCode)
    /// The customer's earlier QPay order turned out paid; open it instead.
    case earlierOrderPaid(orderId: String)
    /// The backend is still closing an earlier invoice or another checkout. Retry shortly.
    case checkoutBusy

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "QPay одоогоор ашиглах боломжгүй байна."
        case .authenticationFailed:
            return "QPay одоогоор ашиглах боломжгүй байна."
        case .invoiceCreationFailed(let message):
            return message ?? "QPay нэхэмжлэх үүсгэж чадсангүй. Дахин оролдоно уу."
        case .paymentCheckFailed:
            return "QPay төлбөрийн төлөвийг шалгаж чадсангүй."
        case .refundPending:
            return "Захиалга цуцлагдсан. Төлбөр буцаах хүсэлт үүслээ."
        case .paymentTimeout:
            return "Төлбөрийн хугацаа дууссан"
        case .invalidResponse:
            return "Буруу хариу ирлээ"
        case .invalidRequest:
            return "Буруу хүсэлт"
        case .serviceUnavailable:
            return "QPay үйлчилгээ түр ажиллахгүй байна."
        case .networkError:
            return "Интернэт холболтоо шалгана уу"
        case .coupon(let code):
            return code.message
        case .earlierOrderPaid:
            return "Таны өмнөх захиалгын төлбөр орсон байна."
        case .checkoutBusy:
            return "Өмнөх төлбөрийг шалгаж байна. Хэдэн секундын дараа дахин оролдоно уу."
        }
    }
}

private struct BackendAddressDTO: Encodable, Sendable {
    let id: String
    let city: String
    let district: String
    let districtId: Int?
    let khoroo: String
    let horooId: Int?
    let building: String
    let apartment: String
    let phone: String?
    let notes: String?
    let isDefault: Bool
    let formatted: String?
}

private struct BackendQPayCheckoutItemDTO: Encodable, Sendable {
    let productId: String
    let size: String
    let quantity: Int
    let color: String?
}

private struct BackendQPayCheckoutRequestDTO: Encodable, Sendable {
    let items: [BackendQPayCheckoutItemDTO]
    let deliveryOption: String
    let deliveryAddress: BackendAddressDTO?
    let notes: String?
    let couponIds: [String]?
}

private struct BackendQPayDeepLinkDTO: Decodable, Sendable {
    let name: String
    let description: String?
    let logo: String?
    let link: String

    func toDomain() -> QPayDeepLink {
        QPayDeepLink(name: name, description: description ?? "", link: link, logo: logo)
    }
}

private struct BackendPaymentSessionDTO: Decodable, Sendable {
    let provider: String
    let status: String
    let invoiceId: String?
    let qrText: String?
    let qrImage: String?
    let deepLinks: [BackendQPayDeepLinkDTO]
    let paidAmount: Int?
    let expiresAt: Date?

    func toInvoice() -> QPayInvoice {
        QPayInvoice(
            invoiceId: invoiceId ?? "",
            qrText: qrText ?? "",
            qrImage: qrImage ?? "",
            urls: deepLinks.map { $0.toDomain() },
            expiresAt: expiresAt ?? Date().addingTimeInterval(900)
        )
    }
}

private struct BackendQPayOrderDTO: Decodable, Sendable {
    let id: String
    let phone: String
    let items: [BackendQPayOrderItemDTO]
    let deliveryOption: String
    let deliveryAddress: BackendQPayOrderAddressDTO?
    let subtotal: Int
    let deliveryFee: Int
    let total: Int
    let status: OrderStatus
    let paymentStatus: PaymentStatus
    let paymentMethod: String
    let paymentSession: BackendPaymentSessionDTO?
    let createdAt: Date

    /// A reused reply with these fields needs an authoritative status check.
    var isClosedCheckout: Bool {
        if paymentStatus == .paid { return false }
        if status == .cancelled || [.expired, .failed, .refunded].contains(paymentStatus) {
            return true
        }
        return paymentSession?.expiresAt.map { $0 <= Date() } ?? false
    }

    func toOrder() -> Order {
        Order(
            id: id,
            phone: phone,
            address: deliveryAddress?.formatted ?? "",
            deliveryOption: deliveryOption,
            items: items.map { item in
                OrderItem(
                    productId: UUID(uuidString: item.productId) ?? item.productId.deterministicUUID,
                    productName: item.productName,
                    productImageURL: item.productImageURL,
                    size: item.size,
                    quantity: item.quantity,
                    price: Decimal(item.unitPrice),
                    color: item.color
                )
            },
            total: Decimal(total),
            status: status,
            paymentMethod: paymentMethod,
            paymentStatus: paymentStatus,
            createdAt: createdAt
        )
    }
}

private struct BackendQPayOrderItemDTO: Decodable, Sendable {
    let productId: String
    let productName: String
    let productImageURL: String?
    let size: String
    let quantity: Int
    let unitPrice: Int
    let color: String?

    private enum CodingKeys: String, CodingKey {
        case productId
        case productName
        case productImageURL = "productImageUrl"
        case size
        case quantity
        case unitPrice
        case color
    }
}

private struct BackendQPayOrderAddressDTO: Decodable, Sendable {
    let formatted: String?
}
