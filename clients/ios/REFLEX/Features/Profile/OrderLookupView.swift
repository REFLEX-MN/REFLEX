import SwiftUI
import REFLEXCore

/// View for displaying user's orders - requires authentication
struct OrderLookupView: View {
    @Environment(AppState.self) private var appState

    @State private var orders: [Order] = []
    @State private var isLoading = false
    @State private var loadErrorMessage: String?
    @State private var selectedOrder: Order?
    @State private var showSelectedOrder = false
    @State private var orderPendingDeleteConfirmation: Order?
    @State private var loadedUserId: String?
    @State private var loadGeneration = UUID()

    private struct RefreshIdentity: Equatable {
        let userId: String?
        let isActive: Bool
    }

    private var filteredOrders: [Order] {
        orders.filter { !$0.isArchived }
    }

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            content
        }
        .navigationTitle("ЗАХИАЛГУУД")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: Spacing.tabBarHeight + Spacing.md) }
        .navigationDestination(isPresented: $showSelectedOrder) {
            if let selectedOrder {
                OrderDetailView(order: selectedOrder)
            }
        }
        .confirmationDialog(
            "Энэ захиалгыг түүхээс устгах уу?",
            isPresented: Binding(
                get: { orderPendingDeleteConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        orderPendingDeleteConfirmation = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let order = orderPendingDeleteConfirmation {
                Button("Устгах", role: .destructive) {
                    Task { await deleteFromHistory(order) }
                }
            }
            Button("Болих", role: .cancel) {}
        } message: {
            if let order = orderPendingDeleteConfirmation {
                Text("#\(order.shortDisplayId) захиалга захиалгын түүхээс нуугдана.")
            }
        }
        .task(id: RefreshIdentity(userId: appState.currentUser?.id, isActive: appState.selectedTab == .profile)) {
            if loadedUserId != appState.currentUser?.id {
                loadGeneration = UUID()
                orders = []
                selectedOrder = nil
                showSelectedOrder = false
                orderPendingDeleteConfirmation = nil
                loadErrorMessage = nil
                isLoading = false
                loadedUserId = appState.currentUser?.id
            }
            guard appState.selectedTab == .profile, appState.currentUser != nil else { return }
            appState.clearUnreadOrderUpdates()
            await loadOrders()
        }
        .onChange(of: appState.pendingOrderNavigation) { _, _ in
            openPendingOrderIfNeeded()
        }
        .refreshable {
            await loadOrders()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && orders.isEmpty {
            ProgressView()
                .scaleEffect(1.2)
        } else if let error = loadErrorMessage, orders.isEmpty {
            errorState(error)
        } else {
            ordersContent
        }
    }

    @ViewBuilder
    private var ordersContent: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                if filteredOrders.isEmpty {
                    OrdersEmptyView()
                } else {
                    ordersList
                }
            }
            .padding(Spacing.screenPadding)
        }
    }

    private var ordersList: some View {
        LazyVStack(spacing: Spacing.md) {
            ForEach(filteredOrders) { order in
                orderRow(order)
            }
        }
    }

    private func orderRow(_ order: Order) -> some View {
        ZStack(alignment: .bottomTrailing) {
            NavigationLink(destination: OrderDetailView(order: order)) {
                OrderLookupCard(order: order)
            }
            .buttonStyle(.plain)

            if order.status == .delivered {
                Button {
                    orderPendingDeleteConfirmation = order
                } label: {
                    Text("Түүхээс устгах")
                        .font(.reflexBody(11))
                        .foregroundColor(.textSecondary.opacity(0.55))
                }
                .buttonStyle(.plain)
                .padding(.trailing, Spacing.md)
                .padding(.bottom, Spacing.sm)
            }
        }
    }

    private func errorState(_ error: String) -> some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundColor(.destructive)
            Text(error)
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)

            Button("Дахин оролдох") {
                Task { await loadOrders() }
            }
            .font(.reflexBody(14, weight: .medium))
            .foregroundColor(.accent)
        }
        .padding(Spacing.screenPadding)
    }

    private func loadOrders() async {
        guard let userId = appState.currentUser?.id else { return }
        let generation = UUID()
        loadGeneration = generation
        let previousOrders = loadedUserId == userId ? orders : []
        isLoading = true
        loadErrorMessage = nil
        defer {
            if loadGeneration == generation { isLoading = false }
        }

        do {
            let latestOrders = try await OrderService.shared.fetchOrders()
            guard !Task.isCancelled, loadGeneration == generation,
                  appState.currentUser?.id == userId,
                  FirebaseConfig.currentUserId == userId else { return }
            orders = latestOrders
            loadedUserId = userId
            openPendingOrderIfNeeded()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, loadGeneration == generation,
                  appState.currentUser?.id == userId,
                  FirebaseConfig.currentUserId == userId else { return }
            orders = previousOrders
            if orders.isEmpty {
                loadErrorMessage = error.localizedDescription
            } else {
                appState.showToast(error.localizedDescription, type: .error)
            }
        }
    }

    private func deleteFromHistory(_ order: Order) async {
        guard let userId = appState.currentUser?.id, loadedUserId == userId else { return }
        do {
            try await OrderService.shared.archiveOrder(orderId: order.id)
            guard !Task.isCancelled, appState.currentUser?.id == userId,
                  FirebaseConfig.currentUserId == userId else { return }
            orders.removeAll { $0.id == order.id }
            appState.showToast("#\(order.shortDisplayId) түүхээс устлаа", type: .success)
        } catch {
            guard !Task.isCancelled, appState.currentUser?.id == userId,
                  FirebaseConfig.currentUserId == userId else { return }
            appState.showToast(error.localizedDescription, type: .error)
        }
    }

    private func openPendingOrderIfNeeded() {
        guard let pendingOrderId = appState.pendingOrderNavigation,
              !pendingOrderId.isEmpty else {
            return
        }

        guard let matchedOrder = orders.first(where: { $0.id == pendingOrderId }) else {
            return
        }

        selectedOrder = matchedOrder
        showSelectedOrder = true
        appState.pendingOrderNavigation = nil
    }

}

// MARK: - Orders Empty View
struct OrdersEmptyView: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "bag")
                .font(.system(size: 48, weight: .light))
                .foregroundColor(.reflexGray)

            Text("Захиалга байхгүй")
                .font(.reflexDisplay(20, weight: .bold))
                .foregroundColor(.textPrimary)

            Text("Та одоогоор захиалга хийгээгүй байна")
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Order Card
struct OrderLookupCard: View {
    let order: Order

    private var displayTotal: String {
        order.total.formattedAsMoney
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "mn_MN")
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: order.createdAt)
    }

    private var previewImageURL: String? {
        order.items.first(where: { $0.productImageURL != nil })?.productImageURL
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            OrderLookupThumbnail(imageURL: previewImageURL)

            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("#\(order.shortDisplayId)")
                            .font(.reflexBody(14, weight: .semibold))
                            .foregroundColor(.textPrimary)

                        Text(formattedDate)
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: Spacing.xs) {
                        OrderStatusBadge(status: order.status, isPickup: order.isPickup)
                        OrderFulfillmentBadge(order: order)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    ForEach(order.items.prefix(3), id: \.productId) { item in
                        HStack {
                            Text(item.productName)
                                .font(.reflexBody(13))
                                .foregroundColor(.textPrimary)
                                .lineLimit(1)

                            Spacer()

                            Text("\(item.size) × \(item.quantity)")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                        }
                    }

                    if order.items.count > 3 {
                        Text("+ \(order.items.count - 3) бүтээгдэхүүн")
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                    }
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Нийт дүн")
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                        Text(displayTotal)
                            .font(.reflexBody(16, weight: .bold))
                            .foregroundColor(.textPrimary)
                    }

                    Spacer()

                    PaymentStatusBadge(status: order.paymentStatus)
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.backgroundSecondary)
        )
    }
}

private struct OrderLookupThumbnail: View {
    let imageURL: String?

    var body: some View {
        ZStack {
            CachedImage(urlString: imageURL)
            if imageURL == nil {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(.textSecondary)
            }
        }
        .frame(width: 84, height: 108)
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
    }
}

struct OrderFulfillmentBadge: View {
    let order: Order

    var body: some View {
        Text(order.fulfillmentDisplayName)
            .font(.reflexBody(11, weight: .medium))
            .foregroundColor(order.isPickup ? .blue : .teal)
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 4)
            .background(
                Capsule().fill((order.isPickup ? Color.blue : Color.teal).opacity(0.14))
            )
    }
}

// MARK: - Status Badges
// Locked v2.1 palette: monochrome status chips (sharp, hairline border).
// In-flight states read white, terminal/dead states read gray. No rainbow.
struct OrderStatusBadge: View {
    let status: OrderStatus
    let isPickup: Bool

    private var textColor: Color {
        switch status {
        case .pending, .confirmed, .processing, .shipped, .delivered: return .textPrimary
        case .cancelled: return .textSecondary
        }
    }

    var body: some View {
        Text(status.displayName(isPickup: isPickup))
            .font(.reflexBody(11, weight: .semibold))
            .foregroundColor(textColor)
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 4)
            .background(
                Rectangle().stroke(Color.hairline, lineWidth: 1)
            )
    }
}

struct PaymentStatusBadge: View {
    let status: PaymentStatus

    private var textColor: Color {
        switch status {
        case .pending, .awaitingPayment, .paid: return .textPrimary
        case .expired, .failed, .refunded: return .textSecondary
        }
    }

    var body: some View {
        Text(status.displayName)
            .font(.reflexBody(11, weight: .semibold))
            .foregroundColor(textColor)
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 4)
            .background(
                Rectangle().stroke(Color.hairline, lineWidth: 1)
            )
    }
}

#Preview {
    NavigationStack {
        OrderLookupView()
            .environment(AppState())
    }
}
