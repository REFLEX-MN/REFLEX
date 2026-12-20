import XCTest
import REFLEXCore
@testable import REFLEXAdmin

final class SalesStoreTests: XCTestCase {
    func testAvailableStockCountsLinesAlreadyInTheSale() async {
        let product = makeAdminProduct(sizes: ["S", "M"], stock: ["S": 2, "M": 4, "XL": 1])
        let store = await MainActor.run { NewSaleStore(saleService: MockManualSaleService(), productService: MockProductService()) }

        await MainActor.run {
            XCTAssertEqual(store.sizes(of: product), ["S", "M", "XL"])
            store.addLine(product: product, size: "S", color: nil, quantity: 2, unitPrice: 90_000)
            store.addLine(product: product, size: "M", color: nil, quantity: 1, unitPrice: 80_000)
            XCTAssertEqual(store.available(product, size: "S"), 0)
            XCTAssertEqual(store.available(product, size: "M"), 3)
            XCTAssertEqual(store.total, 260_000)
        }
    }

    func testRetryOfTheSameSaleReusesItsKeyAndAnEditGetsANewOne() async {
        let service = MockManualSaleService()
        service.recordError = TestServiceError(message: "offline")
        let product = makeAdminProduct()
        let store = await MainActor.run { NewSaleStore(saleService: service, productService: MockProductService()) }
        await MainActor.run {
            store.addLine(product: product, size: "M", color: nil, quantity: 1, unitPrice: 99_000)
        }

        let first = await store.save()
        let retry = await store.save()
        await MainActor.run { store.paymentMethod = .card }
        service.recordError = nil
        let edited = await store.save()

        XCTAssertNil(first)
        XCTAssertNil(retry)
        XCTAssertNotNil(edited)
        XCTAssertEqual(service.keys.count, 3)
        XCTAssertEqual(service.keys[0], service.keys[1])
        XCTAssertNotEqual(service.keys[1], service.keys[2])
        XCTAssertEqual(service.inputs.last?.paymentMethod, .card)
    }

    func testOtherChannelNeedsASiteName() async {
        let store = await MainActor.run { NewSaleStore(saleService: MockManualSaleService(), productService: MockProductService()) }
        await MainActor.run {
            store.addLine(product: makeAdminProduct(), size: "M", color: nil, quantity: 1, unitPrice: 99_000)
            store.channel = .other
            XCTAssertFalse(store.canSave)
            store.channelName = "  Zary.mn "
            XCTAssertTrue(store.canSave)
            XCTAssertEqual(store.makeInput().channelName, "Zary.mn")
        }
    }

    func testTodaySummaryLeavesOutVoidedSales() async {
        let service = MockManualSaleService()
        service.sales = [
            makeManualSale(id: "a", total: 160_000, quantity: 2),
            makeManualSale(id: "b", total: 50_000, quantity: 1, voided: true),
        ]
        let store = await MainActor.run { SalesListStore(service: service) }

        await store.reload()

        await MainActor.run {
            XCTAssertEqual(store.todaySummary.total, 160_000)
            XCTAssertEqual(store.todaySummary.units, 2)
        }
    }
}

final class MockManualSaleService: AdminManualSaleServicing, @unchecked Sendable {
    var sales: [ManualSale] = []
    var recordError: Error?
    private(set) var keys: [String] = []
    private(set) var inputs: [ManualSaleInput] = []

    func fetchSales(limit: Int) async throws -> [ManualSale] {
        sales
    }

    func recordSale(_ input: ManualSaleInput, idempotencyKey: String) async throws -> ManualSale {
        keys.append(idempotencyKey)
        inputs.append(input)
        if let recordError { throw recordError }
        return makeManualSale(id: "saved", total: 99_000, quantity: 1)
    }

    func voidSale(id: String) async throws -> ManualSale {
        makeManualSale(id: id, total: 0, quantity: 1, voided: true)
    }
}

func makeManualSale(id: String, total: Int, quantity: Int, voided: Bool = false) -> ManualSale {
    let now = ISO8601DateFormatter().string(from: Date())
    let json: [String: Any] = [
        "id": id,
        "items": [[
            "productId": "product-1",
            "productName": "Summer Dress",
            "size": "M",
            "quantity": quantity,
            "unitPrice": total / max(quantity, 1),
        ]],
        "channel": "store",
        "paymentMethod": "cash",
        "total": total,
        "soldByUid": "staff",
        "voidedAt": voided ? now : NSNull(),
        "createdAt": now,
        "updatedAt": now,
    ]
    let data = try! JSONSerialization.data(withJSONObject: json)
    return try! JSONDecoder.backendDecoder.decode(ManualSale.self, from: data)
}
