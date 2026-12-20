import Foundation
import Observation
import SwiftUI
import REFLEXCore

protocol AdminManualSaleServicing: Sendable {
    func fetchSales(limit: Int) async throws -> [ManualSale]
    func recordSale(_ input: ManualSaleInput, idempotencyKey: String) async throws -> ManualSale
    func voidSale(id: String) async throws -> ManualSale
}

extension ManualSaleService: AdminManualSaleServicing {}

/// Mongolian message for a failed sales call. Stock and permission errors get
/// their own text; anything else uses the error's own description.
func manualSaleErrorMessage(_ error: Error) -> String {
    if case let BackendAPIError.server(_, response) = error {
        switch response.code {
        case "product_out_of_stock":
            return "Үлдэгдэл хүрэлцэхгүй байна. Барааны жагсаалтыг шинэчилнэ үү."
        case "forbidden":
            return "Борлуулалт бүртгэх эрхгүй байна. Админаас эрх авна уу."
        case "manual_sale_already_voided":
            return "Энэ борлуулалтыг аль хэдийн буцаасан байна."
        default:
            break
        }
    }
    return error.localizedDescription
}

/// The Борлуулалт tab: recent manual sales, newest first.
@MainActor
@Observable
final class SalesListStore {
    private let service: AdminManualSaleServicing
    private var hasLoaded = false

    var state: LoadState<[ManualSale]> = .idle
    var reloadErrorMessage: String?
    var voidingSaleId: String?

    init(service: AdminManualSaleServicing? = nil) {
        self.service = service ?? ManualSaleService()
    }

    var sales: [ManualSale] {
        state.value ?? []
    }

    /// Today's money and pieces in shop time (Ulaanbaatar), voided sales
    /// left out. Counts the loaded list, which is the newest 200 sales.
    var todaySummary: (total: Int, units: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ulaanbaatar") ?? .current
        return sales
            .filter { !$0.isVoided && calendar.isDateInToday($0.createdAt) }
            .reduce(into: (total: 0, units: 0)) { summary, sale in
                summary.total += sale.total
                summary.units += sale.items.reduce(0) { $0 + $1.quantity }
            }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await service.fetchSales(limit: 200))
        } catch {
            if hadLoadedContent {
                reloadErrorMessage = manualSaleErrorMessage(error)
            } else {
                state = .failed(manualSaleErrorMessage(error))
            }
        }
    }

    /// Puts a sale saved by the new-sale form at the top without a reload.
    func insert(_ sale: ManualSale) {
        state = .loaded([sale] + sales.filter { $0.id != sale.id })
    }

    /// Admin undo. Returns an error message, or nil on success.
    func void(_ sale: ManualSale) async -> String? {
        voidingSaleId = sale.id
        defer { voidingSaleId = nil }
        do {
            let voided = try await service.voidSale(id: sale.id)
            state = .loaded(sales.map { $0.id == voided.id ? voided : $0 })
            return nil
        } catch {
            return manualSaleErrorMessage(error)
        }
    }
}

/// The new-sale form: a small cart of lines plus where and how it was paid.
@MainActor
@Observable
final class NewSaleStore {
    struct Line: Identifiable, Hashable {
        let id = UUID()
        let productId: String
        let productName: String
        let imageURL: String?
        let size: String
        let color: String?
        var quantity: Int
        var unitPrice: Int

        var lineTotal: Int { unitPrice * quantity }
    }

    private let saleService: AdminManualSaleServicing
    private let productService: AdminProductServicing
    // One key per distinct sale body: a retry of the same body reuses it, so
    // a save that reached the server but lost its reply never sells twice.
    private var lastAttempt: (input: ManualSaleInput, key: String)?

    var productsState: LoadState<[AdminProduct]> = .idle
    var lines: [Line] = []
    var channel: ManualSaleChannel = .store
    var channelName = ""
    var paymentMethod: ManualSalePayment = .cash
    var note = ""
    var isSaving = false
    var errorMessage: String?

    init(saleService: AdminManualSaleServicing? = nil, productService: AdminProductServicing? = nil) {
        self.saleService = saleService ?? ManualSaleService()
        self.productService = productService ?? LiveAdminProductService()
    }

    var total: Int {
        lines.reduce(0) { $0 + $1.lineTotal }
    }

    var canSave: Bool {
        !lines.isEmpty && !isSaving
            && (channel != .other || !trimmedChannelName.isEmpty)
    }

    private var trimmedChannelName: String {
        channelName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func loadProducts() async {
        guard !productsState.hasValue else { return }
        productsState = .loading
        do {
            productsState = .loaded(try await productService.fetchAllProducts())
        } catch {
            productsState = .failed(error.localizedDescription)
        }
    }

    /// Stock left for one size after the lines already in this sale.
    func available(_ product: AdminProduct, size: String) -> Int {
        let inCart = lines
            .filter { $0.productId == product.id && $0.size == size }
            .reduce(0) { $0 + $1.quantity }
        return max(0, (product.stock[size] ?? 0) - inCart)
    }

    /// Declared sizes first, then any extra size that has a stock entry.
    func sizes(of product: AdminProduct) -> [String] {
        var seen = Set<String>()
        return (product.sizes + product.stock.keys.sorted()).filter { seen.insert($0).inserted }
    }

    func addLine(product: AdminProduct, size: String, color: String?, quantity: Int, unitPrice: Int) {
        lines.append(Line(
            productId: product.id,
            productName: product.name,
            imageURL: product.images.first,
            size: size,
            color: color,
            quantity: quantity,
            unitPrice: unitPrice
        ))
    }

    func removeLines(at offsets: IndexSet) {
        lines.remove(atOffsets: offsets)
    }

    func makeInput() -> ManualSaleInput {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return ManualSaleInput(
            items: lines.map {
                ManualSaleLineInput(productId: $0.productId, size: $0.size, color: $0.color, quantity: $0.quantity, unitPrice: $0.unitPrice)
            },
            channel: channel,
            channelName: channel == .other ? trimmedChannelName : nil,
            paymentMethod: paymentMethod,
            note: trimmedNote.isEmpty ? nil : trimmedNote
        )
    }

    /// Returns the saved sale, or nil with `errorMessage` set.
    func save() async -> ManualSale? {
        guard canSave else { return nil }
        let input = makeInput()
        let key = lastAttempt.flatMap { $0.input == input ? $0.key : nil } ?? UUID().uuidString
        lastAttempt = (input, key)
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            return try await saleService.recordSale(input, idempotencyKey: key)
        } catch {
            errorMessage = manualSaleErrorMessage(error)
            return nil
        }
    }
}
