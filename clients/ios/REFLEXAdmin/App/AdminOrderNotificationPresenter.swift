import SwiftUI
import REFLEXCore

private struct AdminOrderSheetItem: Identifiable {
    let id: String
    let order: AdminOrder
}

@MainActor
enum AdminOrderNotificationPresenter {
    static func resolveOrder(
        orderId: String,
        orderService: AdminOrderServicing? = nil
    ) async -> AdminOrder? {
        // Built here, not as a default argument: default arguments run
        // nonisolated and the live service init is main-actor isolated.
        let orderService = orderService ?? LiveAdminOrderService()
        if let order = try? await orderService.fetchOrder(id: orderId) {
            return order
        }
        let orders = try? await orderService.fetchAllOrders()
        return orders?.first(where: { $0.id == orderId })
    }
}

struct AdminOrderNotificationSheetModifier: ViewModifier {
    @Environment(AdminAppState.self) private var appState
    @State private var presentedOrder: AdminOrderSheetItem?
    @State private var isResolvingOrder = false

    private var canPresentOrderSheet: Bool {
        appState.isAuthenticated && appState.isPINSetup && appState.isPINVerified
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: appState.pendingOrderNavigation) { _, orderId in
                guard canPresentOrderSheet else { return }
                guard let orderId, !orderId.isEmpty else { return }
                Task { await presentOrder(orderId: orderId) }
            }
            .onChange(of: appState.isPINVerified) { _, isVerified in
                guard isVerified, canPresentOrderSheet else { return }
                guard let orderId = appState.pendingOrderNavigation, !orderId.isEmpty else { return }
                Task { await presentOrder(orderId: orderId) }
            }
            .onAppear {
                guard canPresentOrderSheet else { return }
                guard let orderId = appState.pendingOrderNavigation, !orderId.isEmpty else { return }
                Task { await presentOrder(orderId: orderId) }
            }
            .sheet(item: $presentedOrder) { item in
                NavigationStack {
                    // Status changes here must refresh the Orders tab too.
                    AdminOrderDetailView(order: item.order) {
                        appState.ordersDidChange()
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Хаах") {
                                presentedOrder = nil
                            }
                        }
                    }
                }
            }
    }

    private func presentOrder(orderId: String) async {
        guard canPresentOrderSheet else { return }
        guard !isResolvingOrder else { return }
        isResolvingOrder = true
        defer { isResolvingOrder = false }

        appState.selectedTab = .orders
        let order = await AdminOrderNotificationPresenter.resolveOrder(orderId: orderId)
        appState.pendingOrderNavigation = nil

        if let order {
            presentedOrder = AdminOrderSheetItem(id: order.id, order: order)
        } else {
            appState.showToast("Захиалга олдсонгүй", type: .error)
        }
    }
}

extension View {
    func adminOrderNotificationSheet() -> some View {
        modifier(AdminOrderNotificationSheetModifier())
    }
}
