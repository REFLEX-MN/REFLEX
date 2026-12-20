import Foundation
import XCTest
@testable import REFLEXCore

final class CartPersistenceTests: XCTestCase {
    @MainActor
    func testRestartBeforePaidAcknowledgmentDoesNotSubtractTwice() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 2)
        let changedColor = item()
        let update = checkout(for: [original, changedColor], quantity: 3)
        var increased = original
        increased.quantity = 5
        let blue = item(id: changedColor.id, color: "Blue")
        let addedLater = item()
        let currentCart = [increased, blue, addedLater]
        let legacyData = try JSONEncoder().encode([original, changedColor])
        let persistence = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        try persistence.saveItems(currentCart)

        let reconciled = try persistence.reconcile(
            orderId: "paid-order", customerId: "customer", items: currentCart, after: update
        )

        XCTAssertEqual(reconciled.map(\.id), [original.id, blue.id, addedLater.id])
        XCTAssertEqual(reconciled.map(\.quantity), [3, 1, 1])
        // The paid recovery record has not been acknowledged when the process dies.
        let restarted = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        let restored = try restarted.loadItems()
        XCTAssertEqual(restored.map(\.id), reconciled.map(\.id))
        XCTAssertEqual(restored.map(\.quantity), [3, 1, 1])
        XCTAssertEqual(restored.map(\.variant.color), ["Black", "Blue", "Black"])

        let replayed = try restarted.reconcile(
            orderId: "paid-order", customerId: "customer", items: restored, after: update
        )
        XCTAssertEqual(replayed.map(\.id), reconciled.map(\.id))
        XCTAssertEqual(replayed.map(\.quantity), [3, 1, 1])
    }

    @MainActor
    func testFailedReconciliationKeepsCartAndReceiptsUnchangedUntilRetry() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 5)
        let update = checkout(for: [original])
        var failWrites = false
        let persistence = CartPersistence(fileURL: fileURL, writeData: { data, url in
            if failWrites { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: url, options: .atomic)
        })
        try persistence.saveItems([original])
        var visibleCart = try persistence.reconcile(
            orderId: "earlier-order", customerId: "customer", items: [original], after: update
        )
        let savedData = try Data(contentsOf: fileURL)
        failWrites = true

        XCTAssertThrowsError(visibleCart = try persistence.reconcile(
            orderId: "new-order", customerId: "customer", items: visibleCart, after: update
        )) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteOutOfSpace)
        }
        XCTAssertEqual(visibleCart.map(\.quantity), [4])
        XCTAssertEqual(try Data(contentsOf: fileURL), savedData)
        XCTAssertEqual(try persistence.loadItems().map(\.quantity), [4])

        let restarted = CartPersistence(fileURL: fileURL)
        let restored = try restarted.loadItems()
        XCTAssertEqual(restored.map(\.quantity), [4])
        let replayedEarlier = try restarted.reconcile(
            orderId: "earlier-order", customerId: "customer", items: restored, after: update
        )
        XCTAssertEqual(replayedEarlier.map(\.quantity), [4])
        let retried = try restarted.reconcile(
            orderId: "new-order", customerId: "customer", items: replayedEarlier, after: update
        )
        XCTAssertEqual(retried.map(\.quantity), [3], "The failed write must not mark the new order as applied")
    }

    @MainActor
    func testOrdinaryCartEditsPreserveAppliedReceiptsAcrossRestart() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 4)
        let update = checkout(for: [original], quantity: 2)
        let persistence = CartPersistence(fileURL: fileURL)
        var cart = try persistence.reconcile(
            orderId: "paid-order", customerId: "customer", items: [original], after: update
        )
        cart[0].quantity = 6
        let addedLater = item(color: "Blue")
        cart.append(addedLater)
        try persistence.saveItems(cart)

        let restarted = CartPersistence(fileURL: fileURL)
        let editedCart = try restarted.loadItems()
        let replayed = try restarted.reconcile(
            orderId: "paid-order", customerId: "customer", items: editedCart, after: update
        )

        XCTAssertEqual(replayed.map(\.id), [original.id, addedLater.id])
        XCTAssertEqual(replayed.map(\.quantity), [6, 1])
    }

    @MainActor
    func testLegacyCartArrayMigratesOnFirstReconciliation() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 3)
        let legacyData = try JSONEncoder().encode([original])
        let persistence = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        let legacyCart = try persistence.loadItems()
        XCTAssertEqual(legacyCart.map(\.id), [original.id])
        XCTAssertEqual(legacyCart.map(\.quantity), [3])
        let update = checkout(for: [original])

        _ = try persistence.reconcile(
            orderId: "paid-order", customerId: "customer", items: legacyCart, after: update
        )
        let restarted = CartPersistence(fileURL: fileURL)
        let restored = try restarted.loadItems()
        XCTAssertEqual(restored.map(\.quantity), [2])
        let replayed = try restarted.reconcile(
            orderId: "paid-order", customerId: "customer", items: restored, after: update
        )
        XCTAssertEqual(replayed.map(\.quantity), [2])
    }

    @MainActor
    func testBuyNowKeepsCartAndReceiptUsesCustomerAndOrder() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 4)
        let persistence = CartPersistence(fileURL: fileURL)
        let buyNow = checkout(for: [original], clearCartOnSuccess: false)
        let unchanged = try persistence.reconcile(
            orderId: "paid-order", customerId: "first-customer", items: [original], after: buyNow
        )
        XCTAssertEqual(unchanged.map(\.quantity), [4])

        let restarted = CartPersistence(fileURL: fileURL)
        let restored = try restarted.loadItems()
        // Even if a later caller supplies a different source, this order was applied.
        let update = checkout(for: [original])
        let replayed = try restarted.reconcile(
            orderId: "paid-order", customerId: "first-customer", items: restored, after: update
        )
        XCTAssertEqual(replayed.map(\.quantity), [4])
        let otherCustomer = try restarted.reconcile(
            orderId: "paid-order", customerId: "other-customer", items: replayed, after: update
        )
        XCTAssertEqual(otherCustomer.map(\.quantity), [3])
    }

    @MainActor
    func testLogoutClearRemovesCartAndReceiptsDespiteStaleLegacyDefaults() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 3)
        let legacyData = try JSONEncoder().encode([original])
        let persistence = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        let update = checkout(for: [original])
        _ = try persistence.reconcile(
            orderId: "paid-order", customerId: "customer", items: [original], after: update
        )

        try persistence.clear()

        let restarted = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        XCTAssertTrue(try restarted.loadItems().isEmpty)
        try restarted.saveItems([original])
        let reconciled = try restarted.reconcile(
            orderId: "paid-order", customerId: "customer", items: [original], after: update
        )
        XCTAssertEqual(reconciled.map(\.quantity), [2], "Logout must also remove the applied-order marker")
    }

    @MainActor
    func testLogoutClearsExistingCartWhenAtomicReplacementRunsOutOfSpace() async throws {
        let fileURL = try makeFileURL()
        let original = item(quantity: 3)
        let legacyData = try JSONEncoder().encode([original])
        var failWrites = false
        let persistence = CartPersistence(fileURL: fileURL, legacyData: legacyData, writeData: { data, url in
            if failWrites { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: url, options: .atomic)
        })
        try persistence.saveItems([original])
        failWrites = true

        try persistence.clear()

        XCTAssertTrue(try Data(contentsOf: fileURL).isEmpty)
        XCTAssertTrue(try persistence.loadItems().isEmpty)
        let restarted = CartPersistence(fileURL: fileURL, legacyData: legacyData)
        XCTAssertTrue(try restarted.loadItems().isEmpty, "A stale legacy cart must not replace the logout tombstone")
        try restarted.saveItems([item(color: "Blue")])
        XCTAssertEqual(try restarted.loadItems().map(\.variant.color), ["Blue"])
    }

    private func makeFileURL() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CartPersistenceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appendingPathComponent("cart/savedCartItems.json")
    }

    private func item(id: UUID = UUID(), color: String = "Black", quantity: Int = 1) -> CartItem {
        CartItem(
            id: id,
            product: Product(
                sourceId: "dress", name: "Dress", description: "", price: 120000,
                images: [], sizes: [.m], isFeatured: false, isNewArrival: false
            ),
            variant: ProductVariant(id: UUID(), size: .m, color: color, stockCount: 10, sku: "test"),
            quantity: quantity
        )
    }

    private func checkout(for items: [CartItem], quantity: Int = 1, clearCartOnSuccess: Bool = true) -> CheckoutCartUpdate {
        CheckoutCartUpdate(
            paidItems: [OrderItem(
                productId: "dress".deterministicUUID, productName: "Dress", size: "M",
                quantity: quantity, price: 120000, color: "Black"
            )],
            originalLines: items.map(CheckoutCartUpdate.Line.init),
            clearCartOnSuccess: clearCartOnSuccess
        )
    }
}
