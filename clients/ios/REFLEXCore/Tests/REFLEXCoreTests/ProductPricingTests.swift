import XCTest
@testable import REFLEXCore

final class ProductPricingTests: XCTestCase {
    func testZeroSalePriceIsNotDiscounted() {
        let product = Product(
            name: "Invalid Sale",
            description: "",
            price: 120_000,
            salePrice: 0,
            images: [],
            sizes: [],
            isFeatured: false,
            isNewArrival: false
        )

        XCTAssertFalse(product.hasDiscount)
        XCTAssertNil(product.displaySalePrice)
        XCTAssertNil(product.discountPercentage)
        XCTAssertEqual(product.effectivePrice, 120_000)
        XCTAssertEqual(CartItem(product: product, variant: variant(), quantity: 2).totalPrice, 240_000)
    }

    func testPositiveSalePriceBelowPriceIsDiscounted() {
        let product = Product(
            name: "Valid Sale",
            description: "",
            price: 120_000,
            salePrice: 90_000,
            images: [],
            sizes: [],
            isFeatured: false,
            isNewArrival: false
        )

        XCTAssertTrue(product.hasDiscount)
        XCTAssertEqual(product.discountPercentage, 25)
        XCTAssertEqual(product.effectivePrice, 90_000)
        XCTAssertEqual(CartItem(product: product, variant: variant(), quantity: 2).totalPrice, 180_000)
    }

    func testSaleWithPastEndIsOverEvenWithSalePriceSet() {
        let product = saleProduct(endsAt: Date().addingTimeInterval(-60))

        XCTAssertFalse(product.isOnSale())
        XCTAssertFalse(product.hasDiscount)
        XCTAssertNil(product.displaySalePrice)
        XCTAssertNil(product.discountPercentage)
        XCTAssertNil(product.flashSaleEnd())
        XCTAssertEqual(product.effectivePrice, 120_000)
        XCTAssertEqual(CartItem(product: product, variant: variant(), quantity: 2).totalPrice, 240_000)
    }

    func testSaleWithFutureEndIsOnUntilItsEnd() {
        let end = Date().addingTimeInterval(3600)
        let product = saleProduct(endsAt: end)

        XCTAssertTrue(product.hasDiscount)
        XCTAssertEqual(product.discountPercentage, 25)
        XCTAssertEqual(product.flashSaleEnd(), end)
        XCTAssertEqual(product.effectivePrice(at: end.addingTimeInterval(-1)), 90_000)
        // At the end instant the sale is already over.
        XCTAssertFalse(product.isOnSale(at: end))
        XCTAssertEqual(product.effectivePrice(at: end), 120_000)
        XCTAssertNil(product.flashSaleEnd(now: end))
    }

    func testSaleWithoutEndIsNotAFlashSale() {
        let product = saleProduct(endsAt: nil)

        XCTAssertTrue(product.isOnSale(at: .distantFuture))
        XCTAssertNil(product.flashSaleEnd())
    }

    func testStaleAlgoliaHitWithPastSaleEndShowsNoSale() throws {
        let json = """
        {"hits":[
          {"objectID":"ended","name":"Ended","price":120000,"salePrice":90000,"saleEndsAt":"2020-01-01T00:00:00.000Z","active":true},
          {"objectID":"live","name":"Live","price":120000,"salePrice":90000,"saleEndsAt":"2099-01-01T00:00:00Z","active":true},
          {"objectID":"plain","name":"Plain","price":120000,"salePrice":90000,"active":true}
        ],"nbHits":3,"page":0,"nbPages":1,"hitsPerPage":50,"processingTimeMS":1,"query":""}
        """
        let all = try AlgoliaService.products(from: Data(json.utf8), onSaleOnly: false)
        XCTAssertEqual(all.map(\.sourceId), ["ended", "live", "plain"])
        XCTAssertFalse(all[0].hasDiscount)
        XCTAssertEqual(all[0].effectivePrice, 120_000)
        XCTAssertNotNil(all[1].flashSaleEnd())

        let onSale = try AlgoliaService.products(from: Data(json.utf8), onSaleOnly: true)
        XCTAssertEqual(onSale.map(\.sourceId), ["live", "plain"])
    }

    // Review: home and catalog refresh on different schedules, so the newer
    // copy of each product wins, the catalog on ties, in curated order.
    func testUniquedKeepsCuratedOrderAndShowsTheNewestCopy() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        let coatId = UUID(), knitId = UUID(), skirtId = UUID(), bagId = UUID(), blouseId = UUID()
        func product(_ id: UUID, _ name: String, price: Decimal, updatedAt: Date?) -> Product {
            Product(id: id, name: name, description: "", price: price, images: [], sizes: [.m],
                    isFeatured: false, isNewArrival: false, updatedAt: updatedAt)
        }
        let home = [
            product(knitId, "knit", price: 89000, updatedAt: later),      // foreground home refresh
            product(coatId, "coat", price: 249000, updatedAt: earlier),
            product(skirtId, "skirt", price: 119000, updatedAt: later),
            product(blouseId, "blouse", price: 69000, updatedAt: nil),
        ]
        let catalog = [
            product(coatId, "coat", price: 199000, updatedAt: later),    // newer catalog
            product(knitId, "knit", price: 99000, updatedAt: earlier),   // older catalog
            product(skirtId, "skirt", price: 109000, updatedAt: later),  // tie
            product(blouseId, "blouse", price: 59000, updatedAt: nil),   // no times
            product(bagId, "bag", price: 50000, updatedAt: earlier),
        ]

        let merged = (home + catalog).uniqued(withCatalog: catalog)

        XCTAssertEqual(merged.map(\.name), ["knit", "coat", "skirt", "blouse", "bag"])
        XCTAssertEqual(merged.map(\.price), [89000, 199000, 109000, 59000, 50000])
    }

    func testMediaItemsCanBeFilteredBySelectedColor() {
        let product = Product(
            name: "Color Product",
            description: "",
            price: 120_000,
            images: [
                ProductImage(url: "https://example.com/black.jpg", color: "Black", sortOrder: 0),
                ProductImage(url: "https://example.com/red.jpg", color: "Red", sortOrder: 1),
                ProductImage(url: "https://example.com/video.mp4", isVideo: true, sortOrder: 2)
            ],
            sizes: [],
            isFeatured: false,
            isNewArrival: false
        )

        XCTAssertEqual(
            product.mediaItems(for: "red").map(\.url),
            ["https://example.com/red.jpg", "https://example.com/video.mp4"]
        )
        XCTAssertEqual(product.mediaItems(for: "Blue").map(\.url), product.mediaItems.map(\.url))
    }

    private func saleProduct(endsAt: Date?) -> Product {
        Product(
            name: "Timed Sale",
            description: "",
            price: 120_000,
            salePrice: 90_000,
            images: [],
            sizes: [],
            isFeatured: false,
            isNewArrival: false,
            saleEndsAt: endsAt
        )
    }

    private func variant() -> ProductVariant {
        ProductVariant(id: UUID(), size: .m, color: nil, stockCount: 1, sku: "TEST-M")
    }
}
