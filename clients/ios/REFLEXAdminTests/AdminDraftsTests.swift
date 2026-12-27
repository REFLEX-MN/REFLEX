import XCTest
import REFLEXCore
@testable import REFLEXAdmin

final class AdminDraftsTests: XCTestCase {
    func testMarketSearchKeepsVerificationSeparateFromImportedInventory() throws {
        let payload = #"""
        {
          "results": [],
          "savedLeads": [{"market":"tmall","title":"Hoodie","link":"https://detail.tmall.com/item.htm?id=1"}],
          "publicSearch": [{"market":"tmall","status":"verification_required","leads":[]}],
          "truncated":false, "publicEnabled":true
        }
        """#
        let response = try JSONDecoder().decode(MarketSearchResponse.self, from: Data(payload.utf8))
        XCTAssertTrue(response.results.isEmpty)
        XCTAssertEqual(response.savedLeads?.first?.title, "Hoodie")
        XCTAssertEqual(response.publicSearch.first?.status, "verification_required")
    }

    func testImportedDraftPreservesSellerOptionsAndPreorderOnEdit() {
        let product = AdminProduct(id: "market-product", data: [
            "name": "Hoodie", "price": 12000.0, "colors": ["Black"], "status": "draft",
            "isSupplierManaged": true, "sizes": ["M", "L"], "stock": ["M": 2, "L": 1],
            "preorder": ["etaMinDays": 7, "etaMaxDays": 14],
        ])
        XCTAssertTrue(product.isSupplierManaged)
        XCTAssertFalse(makeAdminProduct().isSupplierManaged)
        var draft = ProductDraft(product: product)
        draft.name = "Black hoodie"
        let input = draft.makeInput()
        XCTAssertEqual(input.stock, product.stock)
        XCTAssertEqual(input.expectedStock, product.stock)
        XCTAssertEqual(input.sizes.map(\.rawValue), product.sizes)
        XCTAssertEqual(input.colors, product.colors)
        XCTAssertEqual(input.preorder?.etaMaxDays, 14)
        XCTAssertEqual(input.price, 12000)
    }

    func testProductDraftPreservesUnrepresentedStockAndRemovesOnlySelectedSizes() {
        let product = makeAdminProduct(sizes: ["M"], stock: ["M": 2, "L": 3])
        var draft = ProductDraft(product: product)
        draft.name = "Renamed"
        XCTAssertEqual(draft.makeInput().stock, product.stock)
        draft.stockBySize[.m] = "4"
        XCTAssertEqual(draft.makeInput().stock, ["M": 4, "L": 3])
        draft.selectedSizes.remove(.m)
        XCTAssertEqual(draft.makeInput().stock, ["L": 3])
        XCTAssertEqual(draft.makeInput().expectedStock, product.stock)
    }

    func testProductDraftKeepsEmptyStockUntilAnInventoryControlChanges() {
        var draft = ProductDraft(product: makeAdminProduct(sizes: ["M"], stock: [:]))
        draft.name = "Renamed"
        XCTAssertEqual(draft.makeInput().stock, [:])
        XCTAssertEqual(draft.makeInput().expectedStock, [:])
        draft.stockBySize[.m] = "4"
        XCTAssertEqual(draft.makeInput().stock, ["M": 4])
        XCTAssertEqual(draft.makeInput().expectedStock, [:])
    }

    func testProductDraftKeepsOriginalStockUntilReloaded() {
        let product = makeAdminProduct(id: "stock-baseline")
        var draft = ProductDraft(product: product)
        draft.name = "Renamed"
        XCTAssertEqual(draft.makeInput().expectedStock, product.stock)
        XCTAssertEqual(draft.makeInput().stock, product.stock)

        draft.stockBySize[.m] = "12"
        XCTAssertEqual(draft.makeInput().expectedStock, product.stock)
        XCTAssertEqual(draft.makeInput().stock["M"], 12)
        XCTAssertNil(ProductDraft().makeInput().expectedStock)
    }

    func testProductDraftValidationAndInputMapping() {
        var draft = ProductDraft()
        draft.name = "  Summer Dress "
        draft.description = "  Soft cotton "
        draft.priceText = "149000"
        draft.salePriceText = "99000"
        draft.selectedCategoryId = "dresses"
        draft.isFeatured = true
        draft.isNewArrival = true
        draft.externalURL = " https://facebook.com/post "
        draft.selectedSizes = [.s, .m]
        draft.stockBySize = [.s: "2", .m: "5"]
        draft.existingImageURLs = ["https://example.com/product.jpg"]

        XCTAssertTrue(draft.isValid)

        let input = draft.makeInput()
        XCTAssertEqual(input.name, "Summer Dress")
        XCTAssertEqual(input.description, "Soft cotton")
        XCTAssertEqual(input.price, 149000)
        XCTAssertEqual(input.salePrice, 99000)
        XCTAssertEqual(input.categoryId, "dresses")
        XCTAssertEqual(Set(input.sizes), Set([.s, .m]))
        XCTAssertEqual(input.stock["S"], 2)
        XCTAssertEqual(input.stock["M"], 5)
        XCTAssertEqual(input.existingImageURLs, ["https://example.com/product.jpg"])
        XCTAssertEqual(input.externalUrl, "https://facebook.com/post")
        XCTAssertTrue(input.isFeatured)
        XCTAssertTrue(input.isNewArrival)
    }

    func testProductDraftPreservesExtendedAndShoeSizes() {
        var draft = ProductDraft()
        draft.name = " Shoe Drop "
        draft.description = " Limited release "
        draft.priceText = "245000"
        draft.selectedSizes = [.xxxxl, .size38]
        draft.stockBySize = [.xxxxl: "1", .size38: "4"]
        draft.existingImageURLs = ["https://example.com/shoe.jpg"]

        let input = draft.makeInput()

        XCTAssertEqual(input.sizes.map(\.rawValue), ["XXXXL", "38"])
        XCTAssertEqual(input.stock["XXXXL"], 1)
        XCTAssertEqual(input.stock["38"], 4)
    }

    func testProductDraftEditSendsExpectedStockAndOpenedMedia() {
        let product = makeAdminProduct(
            images: ["https://example.com/a.jpg", "https://example.com/b.jpg"],
            sizes: ["S", "M"],
            stock: ["S": 2, "M": 4]
        )
        var draft = ProductDraft(product: product)
        draft.stockBySize[.m] = "6"
        draft.selectedSizes.insert(.l)
        draft.stockBySize[.l] = "3"
        draft.existingImageURLs = ["https://example.com/a.jpg"]

        let input = draft.makeInput()

        XCTAssertEqual(input.stock, ["S": 2, "M": 6, "L": 3])
        XCTAssertEqual(input.expectedStock, ["S": 2, "M": 4])
        XCTAssertEqual(input.openedMediaURLs, ["https://example.com/a.jpg", "https://example.com/b.jpg"])

        // A new product has nothing to diff against.
        XCTAssertNil(ProductDraft().makeInput().expectedStock)
        XCTAssertNil(ProductDraft().makeInput().openedMediaURLs)
    }

    func testProductDraftPreorderMapping() {
        var draft = ProductDraft()
        draft.name = "Live Dress"
        draft.priceText = "95000"
        draft.selectedSizes = [.m]
        draft.stockBySize = [.m: "3"]
        draft.existingImageURLs = ["https://example.com/dress.jpg"]

        // Off by default: input carries nil (backend stores explicit null).
        XCTAssertFalse(draft.isPreorder)
        XCTAssertNil(draft.makeInput().preorder)

        // On with the default 14/21 window.
        draft.isPreorder = true
        XCTAssertTrue(draft.isValid)
        XCTAssertEqual(draft.makeInput().preorder, ProductPreorder(etaMinDays: 14, etaMaxDays: 21))

        // Inverted or zero windows block saving while the toggle is on.
        draft.preorderMinDaysText = "21"
        draft.preorderMaxDaysText = "14"
        XCTAssertNil(draft.preorderWindow)
        XCTAssertFalse(draft.isValid)

        draft.preorderMinDaysText = "0"
        draft.preorderMaxDaysText = "21"
        XCTAssertFalse(draft.isValid)

        // Toggle back off: the bad window no longer matters, nothing is sent.
        draft.isPreorder = false
        XCTAssertTrue(draft.isValid)
        XCTAssertNil(draft.makeInput().preorder)
    }

    func testCategoryDraftNormalizesCategoryId() {
        var draft = CategoryDraft()
        draft.name = "Даашинз"
        draft.categoryId = " New Arrivals "

        XCTAssertTrue(draft.isValid)
        XCTAssertEqual(draft.normalizedCategoryID, "new-arrivals")
    }

    func testCampaignDraftExternalLinkUsesNormalizedURL() {
        var draft = CampaignDraft()
        draft.title = "Sale"
        draft.existingImageURL = "https://example.com/campaign.jpg"
        draft.linkType = .external
        draft.externalURL = " https://reflex.example/sale "

        XCTAssertTrue(draft.isValid)

        let input = draft.makeInput()
        XCTAssertEqual(input.linkType, .external)
        XCTAssertEqual(input.linkId, "https://reflex.example/sale")
        XCTAssertEqual(input.externalURL, "https://reflex.example/sale")
        XCTAssertEqual(input.ctaText, "ҮЗЭХ")
    }

    func testCampaignDraftRequiresDestinationForLinkedCampaigns() {
        var draft = CampaignDraft()
        draft.title = "Sale"
        draft.existingImageURL = "https://example.com/campaign.jpg"

        draft.linkType = .category
        draft.linkId = ""
        XCTAssertFalse(draft.isValid)

        draft.linkType = .collection
        draft.linkId = ""
        XCTAssertFalse(draft.isValid)

        draft.linkType = .product
        draft.linkId = ""
        XCTAssertFalse(draft.isValid)

        draft.linkType = .external
        draft.externalURL = " "
        XCTAssertFalse(draft.isValid)

        draft.linkType = .collection
        draft.linkId = "winter-2026"
        XCTAssertTrue(draft.isValid)
    }

    func testHomeContentDraftCapsFeaturedProductsAndRoundTripsSettings() {
        var draft = HomeContentDraft()
        draft.featuredHeader = "   "

        for index in 0..<25 {
            draft.toggleFeaturedProduct("product-\(index)")
        }

        XCTAssertEqual(draft.featuredProductIds.count, 20)

        draft.moveFeaturedProduct(from: 0, direction: 1)
        draft.removeFeaturedProduct("product-5")

        let settings = draft.makeSettings()
        XCTAssertEqual(settings.featuredHeader, "Трэнд")
        XCTAssertEqual(settings.featuredProductIds.count, 19)
        XCTAssertEqual(settings.featuredLinkMode, .sameAsHero)
    }
}
