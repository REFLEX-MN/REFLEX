import XCTest
@testable import REFLEXCore

final class CheckoutCartUpdateTests: XCTestCase {
    func testRecoveryPreservesNewItemsAndChangedSizesColorsAndExtraQuantities() {
        let original = item(quantity: 2)
        let changedSize = item()
        let changedColor = item()
        let unpaidVariant = item(size: .l)
        let update = CheckoutCartUpdate(
            paidItems: [paidItem(quantity: 4)],
            originalLines: [original, changedSize, changedColor, unpaidVariant].map(CheckoutCartUpdate.Line.init),
            clearCartOnSuccess: true
        )
        var increased = original
        increased.quantity = 5
        let larger = item(id: changedSize.id, size: .l)
        let blue = item(id: changedColor.id, color: "Blue")
        let anotherProduct = item(productId: "coat")
        let anotherCopy = item()

        let result = update.applying(to: [increased, larger, blue, unpaidVariant, anotherProduct, anotherCopy])

        XCTAssertEqual(result.map(\.id), [original.id, larger.id, blue.id, unpaidVariant.id, anotherProduct.id, anotherCopy.id])
        XCTAssertEqual(result.map(\.quantity), [3, 1, 1, 1, 1, 1])
    }

    func testRemovedOriginalLineDoesNotConsumeANewCopyOfTheSameVariant() {
        let original = item()
        let newCopy = item(quantity: 2)
        let update = CheckoutCartUpdate(
            paidItems: [paidItem()],
            originalLines: [CheckoutCartUpdate.Line(original)],
            clearCartOnSuccess: true
        )

        let result = update.applying(to: [newCopy])

        XCTAssertEqual(result.map(\.id), [newCopy.id])
        XCTAssertEqual(result.map(\.quantity), [2])
    }

    func testDuplicatePaidLinesNeverRemoveMoreThanPaidOrOriginallySubmitted() {
        let first = item(quantity: 2)
        let second = item(quantity: 3)
        var increased = second
        increased.quantity = 5
        let newCopy = item()
        let update = CheckoutCartUpdate(
            paidItems: [paidItem(), paidItem(quantity: 2)],
            originalLines: [first, second].map(CheckoutCartUpdate.Line.init),
            clearCartOnSuccess: true
        )

        let result = update.applying(to: [first, increased, newCopy])

        XCTAssertEqual(result.map(\.id), [second.id, newCopy.id])
        XCTAssertEqual(result.map(\.quantity), [4, 1])
        let morePaid = CheckoutCartUpdate(
            paidItems: [paidItem(quantity: 10)],
            originalLines: [CheckoutCartUpdate.Line(second)],
            clearCartOnSuccess: true
        )
        XCTAssertEqual(morePaid.applying(to: [increased]).map(\.quantity), [2])
    }

    func testLegacyAttemptSubtractsOnlyActualPaidProductsSizesColorsAndQuantities() {
        let black = item(quantity: 4)
        let anotherBlack = item(quantity: 3)
        let blue = item(color: "Blue")
        let noColor = item(color: nil)
        let large = item(size: .l)
        let otherProduct = item(productId: "coat")
        let update = CheckoutCartUpdate(
            paidItems: [paidItem(quantity: 2)], originalLines: nil, clearCartOnSuccess: true
        )

        let result = update.applying(to: [black, anotherBlack, blue, noColor, large, otherProduct])

        XCTAssertEqual(result.map(\.id), [black.id, anotherBlack.id, blue.id, noColor.id, large.id, otherProduct.id])
        XCTAssertEqual(result.map(\.quantity), [2, 3, 1, 1, 1, 1])
    }

    func testOmittedColorMatchesTheBackendsSingleCatalogColor() {
        let original = item(color: nil, colors: ["Black"])
        let update = CheckoutCartUpdate(
            paidItems: [paidItem()], originalLines: [CheckoutCartUpdate.Line(original)], clearCartOnSuccess: true
        )

        XCTAssertTrue(update.applying(to: [original]).isEmpty)
    }

    private func item(
        id: UUID = UUID(), productId: String = "dress", size: ProductSize = .m,
        color: String? = "Black", quantity: Int = 1, colors: [String] = []
    ) -> CartItem {
        CartItem(
            id: id,
            product: Product(
                sourceId: productId, name: productId, description: "", price: 120000,
                images: [], colors: colors, sizes: [.m, .l], isFeatured: false, isNewArrival: false
            ),
            variant: ProductVariant(id: UUID(), size: size, color: color, stockCount: 10, sku: "test"),
            quantity: quantity
        )
    }

    private func paidItem(quantity: Int = 1) -> OrderItem {
        OrderItem(
            productId: "dress".deterministicUUID, productName: "Dress", size: "M",
            quantity: quantity, price: 120000, color: "Black"
        )
    }
}
