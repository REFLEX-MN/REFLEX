import Foundation
import Observation
import REFLEXCore

/// Order list filter chips. `processing` is grouped with `confirmed` so staff
/// see one "confirmed, being prepared" bucket; the detail screen still shows
/// the exact status.
enum OrderListFilter: String, CaseIterable, Identifiable {
    case all = "Бүгд"
    case new = "Шинэ"
    case confirmed = "Баталгаажсан"
    case shipping = "Хүргэлтэнд"
    case done = "Дууссан"
    case cancelled = "Цуцалсан"

    var id: String { rawValue }

    var statuses: Set<OrderStatus>? {
        switch self {
        case .all: return nil
        case .new: return [.pending]
        case .confirmed: return [.confirmed, .processing]
        case .shipping: return [.shipped]
        case .done: return [.delivered]
        case .cancelled: return [.cancelled]
        }
    }
}

@MainActor
@Observable
final class OrderListStore {
    private let orderService: AdminOrderServicing
    private var hasLoaded = false
    private var refreshTokens: [String: UUID] = [:]

    var state: LoadState<[AdminOrder]> = .idle
    var reloadErrorMessage: String?
    var selectedFilter: OrderListFilter = .all
    var searchText = ""
    /// Orders with an inline row action in flight. Guards double-taps and
    /// drives the per-row loading state.
    var updatingOrderIds: Set<String> = []
    var actionErrorMessage: String?

    init(orderService: AdminOrderServicing? = nil) {
        self.orderService = orderService ?? LiveAdminOrderService()
    }

    // Always newest first, regardless of backend ordering.
    var orders: [AdminOrder] {
        (state.value ?? []).sorted {
            ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast)
        }
    }

    func count(for filter: OrderListFilter) -> Int {
        guard let statuses = filter.statuses else { return orders.count }
        return orders.filter { statuses.contains($0.status) }.count
    }

    var filteredOrders: [AdminOrder] {
        var result = orders

        if let statuses = selectedFilter.statuses {
            result = result.filter { statuses.contains($0.status) }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter {
                $0.phone.contains(query) ||
                $0.id.localizedCaseInsensitiveContains(query)
            }
        }

        return result
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    /// Inline row action: moves an order to its next status with the same
    /// backend call as the detail screen, then refreshes that row. Returns
    /// false (with `actionErrorMessage` set) on failure or re-entry.
    @discardableResult
    func advance(order: AdminOrder, to newStatus: OrderStatus) async -> Bool {
        guard !updatingOrderIds.contains(order.id) else { return false }
        updatingOrderIds.insert(order.id)
        defer { updatingOrderIds.remove(order.id) }

        actionErrorMessage = nil
        do {
            try await orderService.updateOrderStatus(orderId: order.id, status: newStatus)
            return await refreshOrder(id: order.id)
        } catch {
            actionErrorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func refreshOrder(id: String) async -> Bool {
        let token = UUID()
        refreshTokens[id] = token
        defer {
            if refreshTokens[id] == token { refreshTokens[id] = nil }
        }
        reloadErrorMessage = nil
        do {
            let updated = try await orderService.fetchOrder(id: id)
            guard refreshTokens[id] == token, var rows = state.value else { return false }
            rows.removeAll { $0.id == id }
            if let updated { rows.append(updated) }
            state = .loaded(rows)
            return true
        } catch {
            guard refreshTokens[id] == token else { return false }
            if updatingOrderIds.contains(id) {
                // The inline action committed. Block another advance from a stale row.
                state = .failed(error.localizedDescription)
                actionErrorMessage = error.localizedDescription
            } else {
                reloadErrorMessage = error.localizedDescription
            }
            return false
        }
    }

    func reload() async {
        let previousOrders = orders
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await orderService.fetchAllOrders())
        } catch {
            if hadLoadedContent {
                state = .loaded(previousOrders)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

@MainActor
@Observable
final class OrderDetailStore {
    private let orderService: AdminOrderServicing

    var currentStatus: OrderStatus
    var currentPaymentStatus: PaymentStatus
    var refundRequest: AdminRefundRequest?
    var isUpdatingStatus = false
    var isUpdatingPayment = false
    var isCreatingRefundRequest = false
    var errorMessage: String?

    init(order: AdminOrder, orderService: AdminOrderServicing? = nil) {
        self.orderService = orderService ?? LiveAdminOrderService()
        self.currentStatus = order.status
        self.currentPaymentStatus = order.paymentStatus
        self.refundRequest = order.refundRequest
    }

    @discardableResult
    func updateStatus(for order: AdminOrder, to newStatus: OrderStatus) async -> Bool {
        guard newStatus != currentStatus else { return true }

        isUpdatingStatus = true
        errorMessage = nil
        defer { isUpdatingStatus = false }

        do {
            try await orderService.updateOrderStatus(orderId: order.id, status: newStatus)
            currentStatus = newStatus
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func updatePaymentStatus(for order: AdminOrder, to newStatus: PaymentStatus) async -> Bool {
        guard newStatus != currentPaymentStatus else { return true }
        if newStatus == .refunded && refundRequest == nil {
            errorMessage = "Эхлээд буцаалтын хүсэлт үүсгэнэ үү"
            return false
        }
        if newStatus == .refunded && (refundRequest?.externalReference?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            errorMessage = "Буцаалтын баталгаажуулалтад гүйлгээний лавлах шаардлагатай"
            return false
        }
        isUpdatingPayment = true
        errorMessage = nil
        defer { isUpdatingPayment = false }

        do {
            // Settlement may cancel unshipped goods or preserve fulfillment.
            let updated = try await orderService.updateOrderPaymentStatus(orderId: order.id, paymentStatus: newStatus)
            currentStatus = updated.status
            currentPaymentStatus = updated.paymentStatus
            refundRequest = updated.refundRequest ?? refundRequest
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func createRefundRequest(for order: AdminOrder, input: AdminRefundRequestInput) async -> Bool {
        isCreatingRefundRequest = true
        errorMessage = nil
        defer { isCreatingRefundRequest = false }

        do {
            refundRequest = try await orderService.createRefundRequest(input)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
