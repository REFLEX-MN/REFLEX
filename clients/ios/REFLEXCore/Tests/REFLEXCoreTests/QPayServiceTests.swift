import XCTest
@testable import REFLEXCore

final class QPayServiceTests: XCTestCase {
    @MainActor
    func testLostResponseRetryReusesPersistedKeyAndRequestAfterServiceRestart() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient(failures: 1)
        let firstService = makeService(client: client, defaults: defaults)
        let address = StructuredDeliveryAddress(district: "SBD", districtId: 1, khoroo: "1", horooId: 2, building: "3", apartment: "4")
        do {
            _ = try await checkout(firstService, structuredDelivery: address)
            XCTFail("Expected a lost response")
        } catch {}
        let retryService = makeService(client: client, defaults: defaults)
        guard case .payment(let retry) = try await checkout(retryService, structuredDelivery: address) else {
            return XCTFail("An unpaid retry should return its payment session")
        }
        let requests = await client.requests
        XCTAssertEqual(retry.orderId, "order-1")
        XCTAssertEqual(requests.count, 2)
        XCTAssertNotNil(requests[0].key)
        XCTAssertEqual(requests[0].key, requests[1].key)
        XCTAssertEqual(requests[0].body, requests[1].body)
        XCTAssertFalse(retryService.isLoading)
    }

    @MainActor
    func testKeyChangesWithCartColorDeliveryNotesOrUser() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient()
        let service = makeService(client: client, defaults: defaults)
        _ = try await checkout(service)
        _ = try await checkout(service)
        _ = try await checkout(service, quantity: 2)
        _ = try await checkout(service, color: "Blue")
        _ = try await checkout(service, address: "Different address")
        _ = try await checkout(service, notes: "Call first")
        _ = try await checkout(service, option: "pickup")
        let otherUser = makeService(client: client, defaults: defaults, userId: "customer-2")
        _ = try await checkout(otherUser, option: "pickup")
        let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertEqual(Set(keys.dropFirst()).count, 7)
    }

    @MainActor
    func testCheckoutSendsCouponIdsOnlyWhenGiven() async throws {
        let client = QPayMockAPIClient()
        _ = try await checkout(makeService(client: client, defaults: makeDefaults()))
        _ = try await checkout(makeService(client: client, defaults: makeDefaults()), couponIds: ["c1", "c2"])
        let bodies = await client.requests.compactMap(\.body).map {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
        XCTAssertNil(bodies[0]?["couponIds"])
        XCTAssertEqual(bodies[1]?["couponIds"] as? [String], ["c1", "c2"])
    }

    @MainActor
    func testCouponAndEarlierOrderErrorsKeepTheAttemptKey() async throws {
        let errors = ["coupon_min_subtotal", "earlier_order_unresolved", "earlier_order_paid"].map { code in
            BackendAPIError.server(statusCode: 409, response: BackendErrorResponse(
                error: "x", code: code, details: code == "earlier_order_paid" ? ["orderId": "order-a"] : nil
            ))
        }
        let client = QPayMockAPIClient(errors: errors)
        let defaults = makeDefaults()
        do {
            _ = try await checkout(makeService(client: client, defaults: defaults), couponIds: ["c1"])
            XCTFail("Expected a coupon error")
        } catch QPayError.coupon(.minSubtotal) {}
        do {
            _ = try await checkout(makeService(client: client, defaults: defaults), couponIds: ["c1"])
            XCTFail("Expected a retryable busy error")
        } catch QPayError.checkoutBusy {}
        do {
            _ = try await checkout(makeService(client: client, defaults: defaults), couponIds: ["c1"])
            XCTFail("Expected the earlier paid order")
        } catch QPayError.earlierOrderPaid(let orderId) {
            XCTAssertEqual(orderId, "order-a")
        }
        _ = try await checkout(makeService(client: client, defaults: defaults), couponIds: ["c1"])
        let keys = await client.requests.compactMap(\.key)
        XCTAssertEqual(keys.count, 4)
        XCTAssertEqual(Set(keys).count, 1)
    }

    @MainActor
    func testChangedDraftCancelsTheEarlierInvoiceBeforeANewCheckout() async throws {
        let client = QPayMockAPIClient()
        let defaults = makeDefaults()
        _ = try await checkout(makeService(client: client, defaults: defaults))
        _ = try await checkout(makeService(client: client, defaults: defaults), address: "Different address")
        let requests = await client.requests
        XCTAssertEqual(requests.map(\.path), [
            "/v1/orders/checkout/qpay", "/v1/orders/order-1/cancel", "/v1/orders/checkout/qpay",
        ])
        XCTAssertNotEqual(requests[0].key, requests[2].key)
    }

    // Invoice A was paid in the bank app while REFLEX was closed; the customer
    // then edits the draft. They get order A back, never a second invoice.
    @MainActor
    func testChangedDraftRecoversAnEarlierOrderPaidWhileClosed() async throws {
        let alreadyPaid = BackendAPIError.server(
            statusCode: 409,
            response: BackendErrorResponse(error: "Payment was already completed", code: "order_already_paid", details: nil)
        )
        let client = QPayMockAPIClient(cancelErrors: [alreadyPaid])
        let defaults = makeDefaults()
        _ = try await checkout(makeService(client: client, defaults: defaults))
        guard case .paid(let order) = try await checkout(makeService(client: client, defaults: defaults), notes: "Call first") else {
            return XCTFail("A paid earlier order must be recovered, not replaced")
        }
        XCTAssertEqual(order.id, "order-1")
        XCTAssertEqual(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1")?.orderId, "order-1")
        let paths = await client.requests.map(\.path)
        XCTAssertEqual(paths, ["/v1/orders/checkout/qpay", "/v1/orders/order-1/cancel", "/v1/orders/order-1"])
    }

    @MainActor
    func testUnsureCancelOfTheEarlierInvoiceKeepsItsAttempt() async throws {
        let client = QPayMockAPIClient(cancelErrors: [.transport("Response lost")])
        let defaults = makeDefaults()
        _ = try await checkout(makeService(client: client, defaults: defaults))
        do {
            _ = try await checkout(makeService(client: client, defaults: defaults), quantity: 2)
            XCTFail("An unsure cancel must stop the changed checkout")
        } catch QPayError.paymentCheckFailed {}
        // Going back to the original draft resumes the original key.
        _ = try await checkout(makeService(client: client, defaults: defaults))
        let checkouts = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }
        XCTAssertEqual(checkouts.count, 2)
        XCTAssertEqual(checkouts[0].key, checkouts[1].key)
    }

    @MainActor
    func testConcurrentSubmissionDoesNotSendSecondRequest() async throws {
        let started = expectation(description: "First checkout is in flight")
        let client = QPayMockAPIClient(paused: true, onRequest: { started.fulfill() })
        let service = makeService(client: client, defaults: makeDefaults())
        let first = Task { try await checkout(service) }
        await fulfillment(of: [started], timeout: 3)
        do {
            _ = try await checkout(service)
            XCTFail("Concurrent submission must be rejected")
        } catch QPayError.invalidRequest {} catch {
            XCTFail("Unexpected error: \(error)")
        }
        await client.resume()
        _ = try await first.value
        let requests = await client.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertFalse(service.isLoading)
    }

    @MainActor
    func testPaidCheckoutSurvivesFailedOrderFetchRestartAndExpiredInvoiceUntilCompletion() async throws {
        for clearCartOnSuccess in [true, false] {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(orderFailures: 1, sessionExpiresAt: "2026-09-13T00:15:00Z")
            let service = makeService(client: client, defaults: defaults)
            _ = try await checkout(service, clearCartOnSuccess: clearCartOnSuccess)
            let status = try await service.getCheckoutStatus(orderId: "order-1")
            XCTAssertTrue(status.isPaid)
            do {
                _ = try await service.getCheckoutOrder(orderId: "order-1")
                XCTFail("Expected the first finalization fetch to fail")
            } catch is URLError {} catch {
                XCTFail("Unexpected error: \(error)")
            }

            let restarted = makeService(client: client, defaults: defaults)
            // A changed draft or source still needs to finish the original paid order.
            guard case .paid(let order) = try await checkout(
                restarted, quantity: 2, clearCartOnSuccess: !clearCartOnSuccess
            ) else { return XCTFail("A paid retry must recover the original order") }
            XCTAssertEqual(order.id, "order-1")
            XCTAssertEqual(order.paymentStatus, .paid)
            XCTAssertEqual(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1")?.clearCartOnSuccess, clearCartOnSuccess)
            _ = try await checkout(makeService(client: client, defaults: defaults))
            let beforeCompletion = await client.requests
            XCTAssertEqual(beforeCompletion.filter { $0.path.hasSuffix("/checkout/qpay") }.count, 1)
            XCTAssertEqual(beforeCompletion.filter { $0.path == "/v1/orders/order-1" }.count, 3)

            do {
                try restarted.completeCheckout(order: order, customerId: "customer-1") { _ in
                    throw URLError(.cannotLoadFromNetwork)
                }
                XCTFail("Expected local finalization to fail")
            } catch is URLError {} catch {
                XCTFail("Unexpected error: \(error)")
            }
            guard case .paid = try await checkout(makeService(client: client, defaults: defaults)) else {
                return XCTFail("Failed completion must keep the paid order recoverable")
            }
            var didComplete = false
            try restarted.completeCheckout(order: order, customerId: "customer-1") { _ in
                XCTAssertNotNil(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
                didComplete = true
            }
            XCTAssertTrue(didComplete)
            guard case .payment = try await checkout(makeService(client: client, defaults: defaults)) else {
                return XCTFail("Successful finalization should allow a new checkout")
            }
            let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
            XCTAssertEqual(keys.count, 2)
            XCTAssertNotEqual(keys.first, keys.last)
        }
    }

    @MainActor
    func testVerifiedRefundReleasesPaidRecoveryAndMatchingRetryKey() async throws {
        for verification in ["recovery", "order", "status"] {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(orderFailures: 1)
            let service = makeService(client: client, defaults: defaults)
            _ = try await checkout(service)
            _ = try await service.getCheckoutStatus(orderId: "order-1")
            do {
                _ = try await service.getCheckoutOrder(orderId: "order-1")
                XCTFail("Expected the paid order fetch to fail before its refund")
            } catch is URLError {}

            await client.setPaymentStatus("refunded")
            let restarted = makeService(client: client, defaults: defaults)
            if verification == "order" {
                let order = try await restarted.getCheckoutOrder(orderId: "order-1")
                XCTAssertEqual(order.paymentStatus, .refunded)
            } else if verification == "status" {
                let status = try await restarted.getCheckoutStatus(orderId: "order-1")
                XCTAssertEqual(status.paymentStatus, "refunded")
            }
            guard case .payment = try await checkout(restarted) else {
                return XCTFail("A verified refund must allow a new checkout through \(verification)")
            }
            XCTAssertNil(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
            _ = try await checkout(restarted)
            let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
            XCTAssertEqual(keys.count, 3)
            XCTAssertNotEqual(keys.first, keys.dropFirst().first)
            XCTAssertEqual(keys.dropFirst().first, keys.last)
        }
    }

    @MainActor
    func testUnverifiedPaidRecoveryPreservesThePaidRecordAndOriginalKey() async throws {
        let failedRecoveries = [
            QPayMockAPIClient(orderFailures: 1),
            QPayMockAPIClient(errors: [.invalidResponse]),
            QPayMockAPIClient(statusPaymentStatus: "unknown_status"),
            QPayMockAPIClient(statusPaymentStatus: "refunded", orderId: "order-other"),
            QPayMockAPIClient(statusPaymentStatus: "awaiting_payment"),
            QPayMockAPIClient(statusPaymentStatus: "expired"),
            QPayMockAPIClient(statusPaymentStatus: "failed"),
        ]
        for client in failedRecoveries {
            let defaults = makeDefaults()
            let originalClient = QPayMockAPIClient(sessionExpiresAt: "2026-09-13T00:15:00Z")
            let original = makeService(client: originalClient, defaults: defaults)
            _ = try await checkout(original)
            _ = try await original.getCheckoutStatus(orderId: "order-1")
            let attempt = defaults.data(forKey: "qpay_checkout_attempt_v1")
            let paidAttempt = defaults.data(forKey: "qpay_paid_checkout_attempt_v1_customer-1")
            do {
                _ = try await checkout(makeService(client: client, defaults: defaults))
                XCTFail("An unverified recovery must block another checkout")
            } catch {}
            XCTAssertEqual(defaults.data(forKey: "qpay_checkout_attempt_v1"), attempt)
            XCTAssertEqual(defaults.data(forKey: "qpay_paid_checkout_attempt_v1_customer-1"), paidAttempt)
            let requests = await client.requests
            XCTAssertEqual(requests.map(\.path), ["/v1/orders/order-1"])
            guard case .paid = try await checkout(original) else {
                return XCTFail("The original paid checkout must remain recoverable")
            }
        }
    }

    @MainActor
    func testRefundOfOldPaidOrderPreservesAnotherCustomersRetry() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient()
        let original = makeService(client: client, defaults: defaults)
        _ = try await checkout(original)
        _ = try await original.getCheckoutStatus(orderId: "order-1")
        let otherClient = QPayMockAPIClient(orderId: "order-2")
        let other = makeService(client: otherClient, defaults: defaults, userId: "customer-2")
        _ = try await checkout(other)

        await client.setPaymentStatus("refunded")
        _ = try await original.getCheckoutOrder(orderId: "order-1")
        _ = try await checkout(other)
        let keys = await otherClient.requests.compactMap(\.key)
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(keys.first, keys.last)
        XCTAssertNil(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
    }

    @MainActor
    func testCompletionUsesOriginalSourceAndCartLinesWhenResumedFromOtherMode() async throws {
        for originallyFromCart in [true, false] {
            for paidBeforeRetry in [true, false] {
                let defaults = makeDefaults()
                let client = QPayMockAPIClient()
                let original = makeService(client: client, defaults: defaults)
                let item = cartItem()
                _ = try await checkout(
                    original, color: "Хар", clearCartOnSuccess: originallyFromCart,
                    cartItems: originallyFromCart ? [item] : nil
                )
                if paidBeforeRetry { _ = try await original.getCheckoutStatus(orderId: "order-1") }
                let restarted = makeService(client: client, defaults: defaults)
                let result = try await checkout(
                    restarted, color: "Хар", clearCartOnSuccess: !originallyFromCart,
                    cartItems: originallyFromCart ? nil : [cartItem()]
                )
                let order: Order
                switch result {
                case .paid(let recovered):
                    XCTAssertTrue(paidBeforeRetry)
                    order = recovered
                case .payment:
                    XCTAssertFalse(paidBeforeRetry)
                    _ = try await restarted.getCheckoutStatus(orderId: "order-1")
                    order = try await restarted.getCheckoutOrder(orderId: "order-1")
                }
                var increasedItem = item
                increasedItem.quantity = 3
                let newItem = cartItem()
                var cart = [increasedItem, newItem]
                try restarted.completeCheckout(order: order, customerId: "customer-1") { update in
                    cart = update.applying(to: cart)
                }
                XCTAssertEqual(cart.map(\.id), [item.id, newItem.id])
                XCTAssertEqual(cart.map(\.quantity), originallyFromCart ? [2, 1] : [3, 1])
                var repeatedCompletion = false
                do {
                    try restarted.completeCheckout(order: order, customerId: "customer-1") { _ in
                        repeatedCompletion = true
                    }
                    XCTFail("Completion must only run once")
                } catch QPayError.paymentCheckFailed {}
                XCTAssertFalse(repeatedCompletion)
                guard case .payment = try await checkout(restarted, color: "Хар") else {
                    return XCTFail("Completion must release the original attempt")
                }
                let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
                XCTAssertEqual(keys.count, paidBeforeRetry ? 2 : 3)
                if !paidBeforeRetry { XCTAssertEqual(keys.first, keys.dropFirst().first) }
                XCTAssertNotEqual(keys.first, keys.last)
            }
        }
    }

    @MainActor
    func testPaidCachedCheckoutReplyWithStaleInvoiceKeepsOriginalSourceAndKey() async throws {
        let defaults = makeDefaults()
        let lostClient = QPayMockAPIClient(failures: 1)
        let item = cartItem()
        do {
            _ = try await checkout(
                makeService(client: lostClient, defaults: defaults), color: "Хар", cartItems: [item]
            )
            XCTFail("Expected a lost checkout reply")
        } catch {}
        let client = QPayMockAPIClient(checkoutPaymentStatus: "paid", sessionExpiresAt: "2026-09-13T00:15:00Z")
        let restarted = makeService(client: client, defaults: defaults)
        guard case .paid(let order) = try await checkout(restarted, color: "Хар", clearCartOnSuccess: false) else {
            return XCTFail("A paid cached reply must finish its original order")
        }
        let newItem = cartItem()
        var cart = [item, newItem]
        try restarted.completeCheckout(order: order, customerId: "customer-1") { update in
            cart = update.applying(to: cart)
        }
        XCTAssertEqual(cart.map(\.id), [newItem.id])
        let firstRequests = await lostClient.requests
        let retryRequests = await client.requests
        XCTAssertEqual(retryRequests.count, 1)
        XCTAssertEqual(firstRequests.first?.key, retryRequests.first?.key)
    }

    @MainActor
    func testCancelledLatePaymentNeverCompletesOrReplacesTheCart() async throws {
        for operation in ["resume", "cancel", "poll"] {
            let defaults = makeDefaults()
            let original = makeService(client: QPayMockAPIClient(), defaults: defaults)
            _ = try await checkout(original)
            if operation == "resume" {
                _ = try await original.getCheckoutStatus(orderId: "order-1")
            }
            let client = QPayMockAPIClient(statusPaymentStatus: "paid", statusOrderStatus: "cancelled")
            let service = makeService(client: client, defaults: defaults)
            do {
                switch operation {
                case "resume": _ = try await checkout(service)
                case "cancel": _ = try await service.cancelCheckout(orderId: "order-1")
                default:
                    var poll = service.pollCheckoutStatus(orderId: "order-1").makeAsyncIterator()
                    _ = try await poll.next()?.get()
                }
                XCTFail("A cancelled paid order must report its pending refund via \(operation)")
            } catch QPayError.refundPending(let orderId) {
                XCTAssertEqual(orderId, "order-1")
            }
            let store = CheckoutAttemptStore(defaults: defaults)
            XCTAssertNil(store.paidAttempt(userId: "customer-1"))
            XCTAssertNil(store.pendingOrderId(userId: "customer-1"))
            let requests = await client.requests
            XCTAssertEqual(requests.count, 1)
            XCTAssertFalse(requests.contains { $0.path.hasSuffix("/checkout/qpay") })
        }
    }

    @MainActor
    func testRecoveryWithoutAQuoteCanOnlyCompleteAnExistingPayment() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient()
        _ = try await checkout(makeService(client: client, defaults: defaults), couponIds: ["c1"])
        let service = makeService(client: client, defaults: defaults)
        let recovered = try await service.recoverExistingPayment(customerId: "customer-1")
        let order = try XCTUnwrap(recovered)
        try service.completeCheckout(order: order, customerId: "customer-1")
        let purchase = AnalyticsService.purchaseParameters(for: order)
        let line = try XCTUnwrap((purchase["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(line["item_id"] as? String, "dress".deterministicUUID.uuidString)
        XCTAssertEqual(line["quantity"] as? Int, 1)
        XCTAssertEqual(line["price"] as? Double, 120000)
        let paths = await client.requests.map(\.path)
        XCTAssertEqual(paths, ["/v1/orders/checkout/qpay", "/v1/orders/order-1/payment-status", "/v1/orders/order-1"])
    }

    @MainActor
    func testCancelAfterPaymentRecoversAndCompletesTheOriginalCheckout() async throws {
        let alreadyPaid = BackendAPIError.server(
            statusCode: 409,
            response: BackendErrorResponse(error: "Payment was already completed", code: "order_already_paid", details: nil)
        )
        let client = QPayMockAPIClient(cancelErrors: [alreadyPaid])
        let service = makeService(client: client, defaults: makeDefaults())
        _ = try await checkout(service)
        let recovered = try await service.cancelCheckout(orderId: "order-1")
        let order = try XCTUnwrap(recovered)
        XCTAssertEqual(order.id, "order-1")
        try service.completeCheckout(order: order, customerId: "customer-1")
        XCTAssertNil(service.currentInvoice)
    }

    @MainActor
    func testDeadlineChecksTheServerAndCanRecoverAfterAConnectionFailure() async throws {
        let client = QPayMockAPIClient(statusErrors: [.transport("Offline")])
        let service = makeService(client: client, defaults: makeDefaults())
        _ = try await checkout(service)
        var offline = service.pollCheckoutStatus(orderId: "order-1", expiresAt: .distantPast).makeAsyncIterator()
        guard case .failure(.networkError) = await offline.next() else {
            return XCTFail("A failed check must not be shown as an expired invoice")
        }
        let end = await offline.next()
        XCTAssertNil(end)
        var retry = service.pollCheckoutStatus(orderId: "order-1", expiresAt: .distantPast).makeAsyncIterator()
        guard case .success(let status) = await retry.next() else {
            return XCTFail("The payment can be confirmed after the local deadline")
        }
        XCTAssertTrue(status.isPaid)
        let order = try await service.getCheckoutOrder(orderId: "order-1")
        try service.completeCheckout(order: order, customerId: "customer-1")
    }

    @MainActor
    func testCancelledCheckoutStartsANewAttempt() async throws {
        let client = QPayMockAPIClient()
        let service = makeService(client: client, defaults: makeDefaults())
        _ = try await checkout(service)
        try await service.cancelCheckout(orderId: "order-1")
        _ = try await checkout(service)
        let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
        XCTAssertEqual(Set(keys).count, 2)
    }

    @MainActor
    func testPaidRecoveryAndCompletionStayWithTheirCustomerWhenAnotherAccountChecksOut() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient()
        let original = makeService(client: client, defaults: defaults)
        _ = try await checkout(original)
        _ = try await original.getCheckoutStatus(orderId: "order-1")
        let order = try await original.getCheckoutOrder(orderId: "order-1")

        let otherClient = QPayMockAPIClient(orderId: "order-2")
        let other = makeService(client: otherClient, defaults: defaults, userId: "customer-2")
        guard case .payment = try await checkout(other) else {
            return XCTFail("Another customer must not recover the original customer's order")
        }
        do {
            try other.completeCheckout(order: order, customerId: "customer-1")
            XCTFail("The current account must match the finalizing customer")
        } catch QPayError.authenticationFailed {} catch {
            XCTFail("Unexpected error: \(error)")
        }
        do {
            try other.completeCheckout(order: order, customerId: "customer-2")
            XCTFail("A different customer cannot complete the original paid attempt")
        } catch QPayError.paymentCheckFailed {} catch {
            XCTFail("Unexpected error: \(error)")
        }

        let restarted = makeService(client: client, defaults: defaults)
        guard case .paid(let recovered) = try await checkout(restarted) else {
            return XCTFail("The original account must retain its paid order")
        }
        XCTAssertEqual(recovered.id, order.id)
        try restarted.completeCheckout(order: recovered, customerId: "customer-1")
        _ = try await checkout(other)
        let originalRequests = await client.requests
        XCTAssertEqual(originalRequests.filter { $0.path.hasSuffix("/checkout/qpay") }.count, 1)
        let otherKeys = await otherClient.requests.compactMap(\.key)
        XCTAssertEqual(otherKeys.count, 2)
        XCTAssertEqual(otherKeys.first, otherKeys.last, "Completing one customer's order must preserve another customer's retry")
    }

    @MainActor
    func testAccountChangeDuringPaidRecoveryPreservesThePaidOrder() async throws {
        let defaults = makeDefaults()
        let initialClient = QPayMockAPIClient()
        let original = makeService(client: initialClient, defaults: defaults)
        _ = try await checkout(original)
        _ = try await original.getCheckoutStatus(orderId: "order-1")
        let started = expectation(description: "Paid order recovery is in flight")
        let client = QPayMockAPIClient(paused: true, onRequest: { started.fulfill() })
        let customer = QPayTestCustomer(id: "customer-1")
        let service = QPayService(apiClient: client, userIdProvider: { customer.id }, checkoutDefaults: defaults)
        let recovery = Task { try await checkout(service) }
        await fulfillment(of: [started], timeout: 3)
        customer.id = "customer-2"
        await client.resume()
        do {
            _ = try await recovery.value
            XCTFail("A paid recovery response for an old customer must be rejected")
        } catch QPayError.authenticationFailed {} catch {
            XCTFail("Unexpected error: \(error)")
        }
        guard case .paid(let order) = try await checkout(makeService(client: initialClient, defaults: defaults)) else {
            return XCTFail("Changing accounts must preserve the original paid order")
        }
        XCTAssertEqual(order.id, "order-1")
        let requests = await client.requests
        XCTAssertEqual(requests.map(\.path), ["/v1/orders/order-1"])
    }

    @MainActor
    func testAccountChangeDuringRefundVerificationPreservesPaidRecovery() async throws {
        let defaults = makeDefaults()
        let initialClient = QPayMockAPIClient()
        let original = makeService(client: initialClient, defaults: defaults)
        _ = try await checkout(original)
        _ = try await original.getCheckoutStatus(orderId: "order-1")
        let savedAttempt = defaults.data(forKey: "qpay_checkout_attempt_v1")
        let savedPaid = defaults.data(forKey: "qpay_paid_checkout_attempt_v1_customer-1")
        let started = expectation(description: "Refund verification is in flight")
        let client = QPayMockAPIClient(paused: true, statusPaymentStatus: "refunded", onRequest: { started.fulfill() })
        let customer = QPayTestCustomer(id: "customer-1")
        let service = QPayService(apiClient: client, userIdProvider: { customer.id }, checkoutDefaults: defaults)
        let recovery = Task { try await checkout(service) }
        await fulfillment(of: [started], timeout: 3)
        customer.id = "customer-2"
        await client.resume()
        do {
            _ = try await recovery.value
            XCTFail("An old customer's refund response must not release their attempt")
        } catch QPayError.authenticationFailed {}
        XCTAssertEqual(defaults.data(forKey: "qpay_checkout_attempt_v1"), savedAttempt)
        XCTAssertEqual(defaults.data(forKey: "qpay_paid_checkout_attempt_v1_customer-1"), savedPaid)
        let requests = await client.requests
        XCTAssertEqual(requests.map(\.path), ["/v1/orders/order-1"])
    }

    @MainActor
    func testLegacyAttemptKeepsItsKeyAndGainsPaidRecovery() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient()
        _ = try await checkout(makeService(client: client, defaults: defaults))
        let data = try XCTUnwrap(defaults.data(forKey: "qpay_checkout_attempt_v1"))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "userId")
        legacy.removeValue(forKey: "clearCartOnSuccess")
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: "qpay_checkout_attempt_v1")

        let restarted = makeService(client: client, defaults: defaults)
        _ = try await checkout(restarted, clearCartOnSuccess: false)
        _ = try await restarted.getCheckoutStatus(orderId: "order-1")
        guard case .paid = try await checkout(makeService(client: client, defaults: defaults)) else {
            return XCTFail("An older saved attempt must support paid recovery")
        }
        XCTAssertEqual(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1")?.clearCartOnSuccess, false)
        let keys = await client.requests.compactMap(\.key)
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(keys.first, keys.last)
    }

    @MainActor
    func testQPayDeliveryAndPickupCarrySelectedColor() async throws {
        let client = QPayMockAPIClient()
        let service = makeService(client: client, defaults: makeDefaults())
        for option in ["delivery", "pickup"] {
            _ = try await checkout(service, color: "Хар", option: option)
            let requests = await client.requests
            let data = try XCTUnwrap(requests.last?.body)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let items = try XCTUnwrap(body["items"] as? [[String: Any]])
            XCTAssertEqual(items.first?["color"] as? String, "Хар")
            XCTAssertEqual(body["deliveryOption"] as? String, option)
            if option == "pickup" { XCTAssertNil(body["deliveryAddress"]) }
        }
        let order = try await service.getCheckoutOrder(orderId: "order-1")
        XCTAssertEqual(order.items.first?.color, "Хар")
    }

    @MainActor
    func testOnlyDefiniteRecoveryRequiredClearsAnAttemptWithoutAnOrderID() async throws {
        let cases: [(BackendAPIError, Bool)] = [
            (.server(statusCode: 409, response: BackendErrorResponse(error: "Closed checkout", code: "checkout_recovery_required", details: nil)), true),
            (.server(statusCode: 500, response: BackendErrorResponse(error: "Unknown result", code: "checkout_recovery_required", details: nil)), false),
            (.server(statusCode: 409, response: BackendErrorResponse(error: "Still pending", code: "idempotency_in_progress", details: nil)), false),
            (.invalidResponse, false),
            (.transport("Response lost"), false),
        ]
        for (error, shouldRotate) in cases {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(errors: [error])
            do {
                _ = try await checkout(makeService(client: client, defaults: defaults))
                XCTFail("Expected the first checkout to fail")
            } catch {}
            _ = try await checkout(makeService(client: client, defaults: defaults))
            let requests = await client.requests
            XCTAssertEqual(requests.count, 2)
            XCTAssertEqual(requests[0].key != requests[1].key, shouldRotate)
            XCTAssertEqual(requests[0].body, requests[1].body)
        }
    }

    @MainActor
    func testOnlyVerifiedTerminalStatusReplacesAnExpiredCachedCheckoutWithOneFreshAttempt() async throws {
        let terminalStatuses = [
            (payment: "expired", order: "pending"),
            (payment: "failed", order: "pending"),
            (payment: "refunded", order: "pending"),
            (payment: "awaiting_payment", order: "cancelled"),
        ]
        for status in terminalStatuses {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(
                failures: 1, statusPaymentStatus: status.payment, statusOrderStatus: status.order,
                sessionExpiresAt: "2026-09-13T00:15:00Z"
            )
            do {
                _ = try await checkout(makeService(client: client, defaults: defaults))
                XCTFail("Expected a lost response")
            } catch {}
            guard case .payment = try await checkout(makeService(client: client, defaults: defaults)) else {
                return XCTFail("A verified terminal order should allow a fresh payment session")
            }
            let requests = await client.requests
            XCTAssertEqual(requests.map(\.path), [
                "/v1/orders/checkout/qpay", "/v1/orders/checkout/qpay",
                "/v1/orders/order-1/payment-status", "/v1/orders/checkout/qpay",
            ])
            let keys = requests.compactMap(\.key)
            guard keys.count == 3 else { return XCTFail("Expected one fresh retry, got \(keys.count) checkout requests") }
            XCTAssertEqual(keys[0], keys[1])
            XCTAssertNotEqual(keys[1], keys[2])
            XCTAssertEqual(requests.first?.body, requests.last?.body)
        }

        // A brand-new key is never retried, even if the invoice looks expired.
        let freshClient = QPayMockAPIClient(sessionExpiresAt: "2026-09-13T00:15:00Z")
        _ = try await checkout(makeService(client: freshClient, defaults: makeDefaults()))
        let freshRequests = await freshClient.requests
        XCTAssertEqual(freshRequests.count, 1)
    }

    @MainActor
    func testPaymentWhileAppIsClosedRecoversOriginalOrderAfterCachedInvoiceExpires() async throws {
        for originallyFromCart in [true, false] {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(sessionExpiresAt: "2026-09-13T00:15:00Z")
            let item = cartItem()
            _ = try await checkout(
                makeService(client: client, defaults: defaults), color: "Хар",
                clearCartOnSuccess: originallyFromCart, cartItems: originallyFromCart ? [item] : nil
            )
            XCTAssertNil(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))

            let restarted = makeService(client: client, defaults: defaults)
            guard case .paid(let order) = try await checkout(
                restarted, color: "Хар", clearCartOnSuccess: !originallyFromCart,
                cartItems: originallyFromCart ? nil : [cartItem()]
            ) else { return XCTFail("Payment made while closed must recover the original paid order") }
            XCTAssertEqual(order.id, "order-1")
            XCTAssertEqual(order.paymentStatus, .paid)
            let paid = try XCTUnwrap(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
            XCTAssertEqual(paid.clearCartOnSuccess, originallyFromCart)
            let requests = await client.requests
            XCTAssertEqual(requests.map(\.path), [
                "/v1/orders/checkout/qpay", "/v1/orders/checkout/qpay",
                "/v1/orders/order-1/payment-status", "/v1/orders/order-1",
            ])
            let keys = requests.compactMap(\.key)
            XCTAssertEqual(keys.count, 2)
            XCTAssertEqual(keys.first, keys.last)
            XCTAssertEqual(paid.key, keys.first)

            var increasedItem = item
            increasedItem.quantity = 3
            let newItem = cartItem()
            var cart = [increasedItem, newItem]
            try restarted.completeCheckout(order: order, customerId: "customer-1") { update in
                cart = update.applying(to: cart)
            }
            XCTAssertEqual(cart.map(\.id), [item.id, newItem.id])
            XCTAssertEqual(cart.map(\.quantity), originallyFromCart ? [2, 1] : [3, 1])
        }
    }

    @MainActor
    func testNewlyVerifiedPaymentSurvivesFailedOrderFetchAndAnotherRestart() async throws {
        let defaults = makeDefaults()
        let client = QPayMockAPIClient(orderFailures: 1, sessionExpiresAt: "2026-09-13T00:15:00Z")
        _ = try await checkout(makeService(client: client, defaults: defaults), clearCartOnSuccess: false)
        do {
            _ = try await checkout(makeService(client: client, defaults: defaults))
            XCTFail("Expected the paid order fetch to fail")
        } catch QPayError.networkError(_) {} catch {
            XCTFail("Unexpected error: \(error)")
        }
        let paid = try XCTUnwrap(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
        XCTAssertEqual(paid.orderId, "order-1")
        XCTAssertFalse(paid.clearCartOnSuccess)

        guard case .paid(let order) = try await checkout(
            makeService(client: client, defaults: defaults), quantity: 2, notes: "Changed after restart"
        ) else { return XCTFail("The paid record must block a new checkout even after the draft changes") }
        XCTAssertEqual(order.id, "order-1")
        let requests = await client.requests
        XCTAssertEqual(requests.map(\.path), [
            "/v1/orders/checkout/qpay", "/v1/orders/checkout/qpay",
            "/v1/orders/order-1/payment-status", "/v1/orders/order-1", "/v1/orders/order-1",
        ])
        XCTAssertEqual(Set(requests.compactMap(\.key)), [paid.key])
    }

    @MainActor
    func testColdRestartsWithoutVerifiedStatusKeepOriginalKeyAndReturnedOrder() async throws {
        let expiredAt = "2026-09-13T00:15:00Z"
        let unavailable = BackendAPIError.transport("Status unavailable")
        let recoveryRequired = BackendAPIError.server(
            statusCode: 409,
            response: BackendErrorResponse(error: "Cannot verify order", code: "checkout_recovery_required", details: nil)
        )
        let clients = [
            QPayMockAPIClient(statusErrors: [unavailable, unavailable], sessionExpiresAt: expiredAt),
            QPayMockAPIClient(statusErrors: [.invalidResponse, .invalidResponse], sessionExpiresAt: expiredAt),
            QPayMockAPIClient(statusErrors: [recoveryRequired, recoveryRequired], sessionExpiresAt: expiredAt),
            QPayMockAPIClient(statusPaymentStatus: "unknown_status", sessionExpiresAt: expiredAt),
            QPayMockAPIClient(statusPaymentStatus: "pending", sessionExpiresAt: expiredAt),
            QPayMockAPIClient(statusPaymentStatus: "awaiting_payment", sessionExpiresAt: expiredAt),
        ]
        for client in clients {
            let defaults = makeDefaults()
            let lostClient = QPayMockAPIClient(failures: 1, sessionExpiresAt: expiredAt)
            do {
                _ = try await checkout(makeService(client: lostClient, defaults: defaults), clearCartOnSuccess: false)
                XCTFail("Expected a lost first reply")
            } catch {}
            let firstRequests = await lostClient.requests
            let originalKey = try XCTUnwrap(firstRequests.first?.key)
            for _ in 0..<2 {
                do {
                    _ = try await checkout(makeService(client: client, defaults: defaults))
                    XCTFail("An uncertain payment status must block a fresh checkout")
                } catch {}
                let data = try XCTUnwrap(defaults.data(forKey: "qpay_checkout_attempt_v1"))
                let attempt = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertEqual(attempt["key"] as? String, originalKey)
                XCTAssertEqual(attempt["orderId"] as? String, "order-1")
                XCTAssertEqual(attempt["clearCartOnSuccess"] as? Bool, false)
                XCTAssertNil(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1"))
            }
            let requests = await client.requests
            XCTAssertEqual(requests.map(\.path), [
                "/v1/orders/checkout/qpay", "/v1/orders/order-1/payment-status",
                "/v1/orders/checkout/qpay", "/v1/orders/order-1/payment-status",
            ])
            XCTAssertEqual(requests.compactMap(\.key), [originalKey, originalKey])

            guard case .paid = try await checkout(makeService(client: lostClient, defaults: defaults)) else {
                return XCTFail("A later successful check must still recover the original paid order")
            }
            XCTAssertEqual(CheckoutAttemptStore(defaults: defaults).paidAttempt(userId: "customer-1")?.key, originalKey)
            let recoveredRequests = await lostClient.requests
            XCTAssertEqual(recoveredRequests.compactMap(\.key), [originalKey, originalKey])
        }
    }

    @MainActor
    func testAuthoritativeLiveInvoiceResumesClosedCachedReplyWithoutFreshCheckout() async throws {
        let statuses = [
            (cached: "awaiting_payment", verified: "awaiting_payment"),
            (cached: "expired", verified: "awaiting_payment"),
            (cached: "failed", verified: "pending"),
            (cached: "refunded", verified: "awaiting_payment"),
        ]
        for status in statuses {
            let defaults = makeDefaults()
            let client = QPayMockAPIClient(
                statusPaymentStatus: status.verified, checkoutPaymentStatus: status.cached,
                sessionExpiresAt: "2026-09-13T00:15:00Z", statusSessionExpiresAt: "2099-09-13T00:15:00Z"
            )
            _ = try await checkout(makeService(client: client, defaults: defaults))
            let restarted = makeService(client: client, defaults: defaults)
            guard case .payment(let session) = try await checkout(restarted) else {
                return XCTFail("The verified live invoice should remain payable")
            }
            XCTAssertEqual(session.orderId, "order-1")
            XCTAssertEqual(session.invoice.invoiceId, "invoice-1")
            XCTAssertGreaterThan(session.invoice.expiresAt, Date())
            XCTAssertEqual(restarted.currentInvoice?.expiresAt, session.invoice.expiresAt)
            let requests = await client.requests
            XCTAssertEqual(requests.map(\.path), [
                "/v1/orders/checkout/qpay", "/v1/orders/checkout/qpay", "/v1/orders/order-1/payment-status",
            ])
            let keys = requests.compactMap(\.key)
            XCTAssertEqual(keys.count, 2)
            XCTAssertEqual(keys.first, keys.last)
        }
    }

    @MainActor
    func testRefundedStatusClearsCompletedCheckoutKey() async throws {
        let client = QPayMockAPIClient(statusPaymentStatus: "refunded")
        let service = makeService(client: client, defaults: makeDefaults())
        _ = try await checkout(service)
        let status = try await service.getCheckoutStatus(orderId: "order-1")
        XCTAssertEqual(status.paymentStatus, "refunded")
        XCTAssertFalse(status.isPaid)
        _ = try await checkout(service)
        let keys = await client.requests.filter { $0.path.hasSuffix("/checkout/qpay") }.compactMap(\.key)
        XCTAssertEqual(Set(keys).count, 2)
    }

    @MainActor
    func testPaymentOperationsRequireAnIdentifiedUserBeforeSending() async {
        let client = QPayMockAPIClient()
        let service = QPayService(apiClient: client, userIdProvider: { nil }, checkoutDefaults: makeDefaults())
        for operation in PaymentOperation.allCases {
            do {
                try await perform(operation, on: service)
                XCTFail("Expected authentication failure for \(operation)")
            } catch QPayError.authenticationFailed {} catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
        let requests = await client.requests
        XCTAssertTrue(requests.isEmpty)
    }

    @MainActor
    func testAccountChangeRejectsInFlightResponsesWithoutClearingTheOriginalAttempt() async throws {
        for operation in PaymentOperation.allCases {
            let defaults = makeDefaults()
            let initialClient = QPayMockAPIClient()
            guard case .payment(let session) = try await checkout(makeService(client: initialClient, defaults: defaults)) else {
                return XCTFail("Expected an unpaid checkout")
            }
            let started = expectation(description: "\(operation) is in flight")
            let client = QPayMockAPIClient(paused: true, onRequest: { started.fulfill() })
            let customer = QPayTestCustomer(id: "customer-1")
            let service = QPayService(apiClient: client, userIdProvider: { customer.id }, checkoutDefaults: defaults)
            service.currentInvoice = session.invoice

            let response = Task { try await perform(operation, on: service) }
            await fulfillment(of: [started], timeout: 3)
            customer.id = "customer-2"
            await client.resume()

            do {
                try await response.value
                XCTFail("An old customer's \(operation) response must be rejected")
            } catch QPayError.authenticationFailed {} catch {
                XCTFail("Unexpected error: \(error)")
            }

            XCTAssertEqual(service.currentInvoice?.invoiceId, session.invoice.invoiceId)
            _ = try await checkout(makeService(client: initialClient, defaults: defaults))
            let requests = await initialClient.requests
            XCTAssertEqual(requests.count, 2)
            XCTAssertEqual(requests[0].key, requests[1].key, "A stale response must preserve the original retry key")
        }
    }

    @MainActor
    func testPollingEndsWhenCustomerChangesDuringAStatusRequest() async {
        let started = expectation(description: "Status request is in flight")
        let ended = expectation(description: "Polling has ended")
        let client = QPayMockAPIClient(paused: true, statusPaymentStatus: "awaiting_payment", onRequest: { started.fulfill() })
        let customer = QPayTestCustomer(id: "customer-1")
        let service = QPayService(apiClient: client, userIdProvider: { customer.id }, checkoutDefaults: makeDefaults())
        let polling = Task {
            var authenticationFailures = 0
            for await result in service.pollCheckoutStatus(orderId: "order-1") {
                if case .failure(.authenticationFailed) = result {
                    authenticationFailures += 1
                }
            }
            ended.fulfill()
            return authenticationFailures
        }
        await fulfillment(of: [started], timeout: 3)
        customer.id = "customer-2"
        await client.resume()
        await fulfillment(of: [ended], timeout: 3)
        polling.cancel()
        let authenticationFailures = await polling.value
        let requests = await client.requests
        XCTAssertEqual(authenticationFailures, 1)
        XCTAssertEqual(requests.count, 1)
    }

    func testCheckoutColorRemainsOptionalForOldPayloads() throws {
        for json in [
            #"{"productId":"dress","size":"M","quantity":1}"#,
            #"{"productId":"dress","size":"M","quantity":1,"color":null}"#,
        ] {
            let item = try JSONDecoder().decode(QPayCheckoutItemRequest.self, from: Data(json.utf8))
            XCTAssertNil(item.color)
        }
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "reflex-checkout-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func makeService(client: QPayMockAPIClient, defaults: UserDefaults, userId: String = "customer-1") -> QPayService {
        QPayService(apiClient: client, userIdProvider: { userId }, checkoutDefaults: defaults)
    }

    private func cartItem() -> CartItem {
        CartItem(
            product: Product(
                sourceId: "dress", name: "Dress", description: "", price: 120000,
                images: [], sizes: [.m], isFeatured: false, isNewArrival: false
            ),
            variant: ProductVariant(id: UUID(), size: .m, color: "Хар", stockCount: 5, sku: "dress-M"),
            quantity: 1
        )
    }

    private enum PaymentOperation: CaseIterable {
        case checkout, status, order, cancel
    }

    @MainActor
    private func perform(_ operation: PaymentOperation, on service: QPayService) async throws {
        switch operation {
        case .checkout:
            _ = try await checkout(service)
        case .status:
            _ = try await service.getCheckoutStatus(orderId: "order-1")
        case .order:
            _ = try await service.getCheckoutOrder(orderId: "order-1")
        case .cancel:
            try await service.cancelCheckout(orderId: "order-1")
        }
    }

    @MainActor
    private func checkout(
        _ service: QPayService,
        quantity: Int = 1,
        color: String = "Black",
        address: String = "UB, SBD, 1, 3, 4",
        notes: String? = nil,
        option: String = "delivery",
        structuredDelivery: StructuredDeliveryAddress? = nil,
        clearCartOnSuccess: Bool = true,
        cartItems: [CartItem]? = nil,
        couponIds: [String] = []
    ) async throws -> QPayCheckoutResult {
        try await service.createCheckoutSession(
            items: [QPayCheckoutItemRequest(productId: "dress", size: "M", quantity: quantity, color: color)],
            deliveryOption: option,
            deliveryAddress: address,
            structuredDelivery: structuredDelivery,
            notes: notes,
            clearCartOnSuccess: clearCartOnSuccess,
            cartItems: cartItems,
            couponIds: couponIds
        )
    }

    func testPaymentPollingBacksOffAndStopsAtThreeSeconds() {
        var interval = QPayService.initialPollIntervalNanoseconds

        for _ in 0..<20 {
            interval = QPayService.nextPollInterval(interval)
        }

        XCTAssertEqual(interval, QPayService.maximumPollIntervalNanoseconds)
        XCTAssertEqual(
            QPayService.nextPollInterval(interval),
            QPayService.maximumPollIntervalNanoseconds
        )
    }
}

private final class QPayTestCustomer: @unchecked Sendable {
    private let lock = NSLock()
    private var storedId: String

    init(id: String) {
        storedId = id
    }

    var id: String {
        get { lock.withLock { storedId } }
        set { lock.withLock { storedId = newValue } }
    }
}

private actor QPayMockAPIClient: APIClientProtocol {
    struct Request: Sendable {
        let path: String
        let key: String?
        let body: Data?
    }

    private(set) var requests: [Request] = []
    private var failures: Int
    private var orderFailures: Int
    private let paused: Bool
    private var errors: [BackendAPIError]
    private var statusErrors: [BackendAPIError]
    private var cancelErrors: [BackendAPIError]
    private var statusPaymentStatus: String
    private let statusOrderStatus: String
    private let checkoutPaymentStatus: String
    private let sessionExpiresAt: String
    private let statusSessionExpiresAt: String?
    private let orderId: String
    private let onRequest: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, Never>?

    init(
        failures: Int = 0,
        orderFailures: Int = 0,
        paused: Bool = false,
        errors: [BackendAPIError] = [],
        statusErrors: [BackendAPIError] = [],
        cancelErrors: [BackendAPIError] = [],
        statusPaymentStatus: String = "paid",
        statusOrderStatus: String = "pending",
        checkoutPaymentStatus: String = "awaiting_payment",
        sessionExpiresAt: String = "2099-09-13T00:15:00Z",
        statusSessionExpiresAt: String? = nil,
        orderId: String = "order-1",
        onRequest: @escaping @Sendable () -> Void = {}
    ) {
        self.failures = failures
        self.orderFailures = orderFailures
        self.paused = paused
        self.errors = errors
        self.statusErrors = statusErrors
        self.cancelErrors = cancelErrors
        self.statusPaymentStatus = statusPaymentStatus
        self.statusOrderStatus = statusOrderStatus
        self.checkoutPaymentStatus = checkoutPaymentStatus
        self.sessionExpiresAt = sessionExpiresAt
        self.statusSessionExpiresAt = statusSessionExpiresAt
        self.orderId = orderId
        self.onRequest = onRequest
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }

    func setPaymentStatus(_ status: String) {
        statusPaymentStatus = status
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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        requests.append(Request(path: path, key: idempotencyKey, body: try body.map { try encoder.encode($0) }))
        onRequest()
        if paused { await withCheckedContinuation { continuation = $0 } }
        if !errors.isEmpty { throw errors.removeFirst() }
        if failures > 0 {
            failures -= 1
            throw URLError(.timedOut)
        }
        if path.hasSuffix("/payment-status"), !statusErrors.isEmpty {
            throw statusErrors.removeFirst()
        }
        if path.hasSuffix("/cancel"), !cancelErrors.isEmpty {
            throw cancelErrors.removeFirst()
        }
        if path == "/v1/orders/\(orderId)", orderFailures > 0 {
            orderFailures -= 1
            throw URLError(.timedOut)
        }
        let isCheckout = path.hasSuffix("/checkout/qpay")
        let paymentStatus = isCheckout ? checkoutPaymentStatus : statusPaymentStatus
        let orderStatus = isCheckout ? "pending" : statusOrderStatus
        let expiresAt = isCheckout ? sessionExpiresAt : (statusSessionExpiresAt ?? sessionExpiresAt)
        let response = """
        {
          "id":"\(orderId)","phone":"99112233","deliveryOption":"delivery",
          "items":[{"productId":"dress","productName":"Dress","size":"M","quantity":1,"unitPrice":120000,"color":"Хар"}],
          "subtotal":120000,"deliveryFee":5000,"total":125000,"status":"\(orderStatus)",
          "paymentStatus":"\(paymentStatus)","paymentMethod":"qpay","createdAt":"2026-09-13T00:00:00Z",
          "paymentSession":{"provider":"qpay","status":"awaiting_payment","invoiceId":"invoice-1","qrText":"qa-only","deepLinks":[],"expiresAt":"\(expiresAt)"}
        }
        """
        return try JSONDecoder.backendDecoder.decode(Response.self, from: Data(response.utf8))
    }
}
