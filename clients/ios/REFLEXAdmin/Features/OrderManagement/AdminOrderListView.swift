import SwiftUI
import REFLEXCore

// Landing screen: the newest orders as dense rows with a colored status
// spine on the left edge, tracked-caps status words and an inline next-step
// action per row (НЭМЭЛТ). The inline button reuses the exact state logic of
// the detail screen via AdminOrderFlow.
struct AdminOrderListView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = OrderListStore()
    @State private var confirmDeliverOrder: AdminOrder?

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminMasthead()
                    AdminScreenTitle(title: "Захиалга", note: todayNote)
                    AdminPushDiagnosticsBar()
                    AdminSearchField(title: "Утас эсвэл захиалгын дугаар", text: $store.searchText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.xs) {
                            ForEach(OrderListFilter.allCases) { filter in
                                OrderFilterChip(
                                    title: filter.rawValue,
                                    count: store.count(for: filter),
                                    isSelected: store.selectedFilter == filter
                                ) {
                                    store.selectedFilter = filter
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .onChange(of: appState.orderChange) { _, change in
            guard let change else { return }
            Task { await store.refreshOrder(id: change.orderId) }
        }
        .onChange(of: store.state.errorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
        .onChange(of: store.actionErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
        // "Delivered" is terminal, so the inline deliver action goes through
        // the same confirmation as the detail screen's primary button.
        .alert(
            "Захиалга \(orderNumber(confirmDeliverOrder)) хүргэгдсэн үү?",
            isPresented: Binding(
                get: { confirmDeliverOrder != nil },
                set: { if !$0 { confirmDeliverOrder = nil } }
            ),
            presenting: confirmDeliverOrder
        ) { order in
            Button("Тийм, хүргэгдсэн") {
                Task { await advance(order: order, to: .delivered) }
            }
            Button("Үгүй, буцах", role: .cancel) {}
        } message: { _ in
            Text("Захиалга дууссан гэж тэмдэглэгдэнэ. Дараа нь өөрчлөх боломжгүй.")
        }
    }

    private var todayNote: String? {
        let calendar = Calendar.current
        let todayCount = store.orders.filter {
            guard let createdAt = $0.createdAt else { return false }
            return calendar.isDateInToday(createdAt)
        }.count
        return todayCount > 0 ? "өнөөдөр \(todayCount)" : nil
    }

    private func orderNumber(_ order: AdminOrder?) -> String {
        guard let order else { return "" }
        return "#\(order.id.prefix(8).uppercased())"
    }

    @ViewBuilder
    private var content: some View {
        if store.state.isLoading {
            AdminCenteredLoadingView(title: "Захиалга ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Захиалга ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.filteredOrders.isEmpty {
            AdminEmptyStateView(
                icon: "bag",
                title: "Захиалга олдсонгүй",
                message: "Хайлтын нөхцөл эсвэл төлөвөө өөрчлөөд дахин оролдоно уу."
            )
        } else {
            List {
                ForEach(store.filteredOrders) { order in
                    AdminOrderRow(
                        order: order,
                        isUpdating: store.updatingOrderIds.contains(order.id),
                        onAdvance: { newStatus in
                            if newStatus == .delivered {
                                confirmDeliverOrder = order
                            } else {
                                Task { await advance(order: order, to: newStatus) }
                            }
                        }
                    )
                    // Invisible link keeps row-tap navigation without the
                    // trailing chevron; the inline button handles its own taps.
                    .background(
                        NavigationLink(destination: AdminOrderDetailView(order: order) {
                            Task { await store.refreshOrder(id: order.id) }
                        }) {
                            EmptyView()
                        }
                        .opacity(0)
                    )
                    .listRowBackground(Color.adminBackground)
                    .listRowSeparatorTint(Color.adminHairline)
                    .listRowInsets(
                        EdgeInsets(
                            top: Spacing.sm,
                            leading: 0,
                            bottom: Spacing.sm,
                            trailing: Spacing.screenPadding
                        )
                    )
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func advance(order: AdminOrder, to newStatus: OrderStatus) async {
        let didAdvance = await store.advance(order: order, to: newStatus)
        if didAdvance {
            appState.showToast("Захиалгын төлөв шинэчлэгдлээ", type: .success)
        }
    }
}

// Labeled filter button: word + count, 44pt tall.
struct OrderFilterChip: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xxs) {
                Text(title)
                    .font(.reflexBody(15, weight: isSelected ? .bold : .medium))

                if count > 0 {
                    Text("\(count)")
                        .font(.reflexBody(15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(isSelected ? .adminOnAccent : .adminTextSecondary)
                        .padding(.horizontal, isSelected ? 5 : 0)
                        .background(isSelected ? Color.adminAccent : .clear)
                }
            }
            .foregroundColor(isSelected ? .adminTextPrimary : .adminTextSecondary)
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: 44)
            .overlay(
                Rectangle()
                    .stroke(isSelected ? Color.adminTextPrimary : Color.adminHairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// One order: colored spine at the left edge, heavy tabular id and money,
// tracked-caps status, one meta line, then the inline next-step action.
struct AdminOrderRow: View {
    let order: AdminOrder
    var isUpdating = false
    var onAdvance: ((OrderStatus) -> Void)? = nil

    private var formattedTotal: String {
        Decimal(order.total).formattedAsMoney
    }

    private var statusCapsText: String {
        var text = AdminOrderStatusStyle.label(for: order.status)
        if order.status == .pending {
            text += order.paymentStatus == .paid ? " · Төлөгдсөн" : " · Төлбөр хүлээж байна"
        }
        return text
    }

    /// "10 мин", "3 цаг", "өчигдөр", then a short date.
    private var ageText: String {
        guard let createdAt = order.createdAt else { return "" }
        let minutes = Int(Date().timeIntervalSince(createdAt) / 60)
        if minutes < 60 { return "\(max(minutes, 0)) мин" }
        if minutes < 24 * 60 { return "\(minutes / 60) цаг" }
        if Calendar.current.isDateInYesterday(createdAt) { return "өчигдөр" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        return formatter.string(from: createdAt)
    }

    private var metaText: String {
        var parts = [order.phone]
        let itemCount = order.items.reduce(0) { $0 + $1.quantity }
        if itemCount > 0 {
            parts.append("\(itemCount) бараа")
        }
        if !order.paymentMethod.isEmpty {
            parts.append(order.paymentMethod.uppercased())
        }
        return parts.joined(separator: " · ")
    }

    private var nextStep: (title: String, status: OrderStatus)? {
        AdminOrderFlow.nextStep(for: order.status, hasPreorderItems: order.hasPreorderItems)
    }

    private var isBlockedByUnpaidQPay: Bool {
        AdminOrderFlow.isBlockedByUnpaidQPay(
            paymentMethod: order.paymentMethod,
            paymentStatus: order.paymentStatus
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("#\(order.id.prefix(8).uppercased())")
                    .font(.reflexBody(17, weight: .heavy))
                    .monospacedDigit()
                    .foregroundColor(.adminTextPrimary)

                Spacer()

                Text(formattedTotal)
                    .font(.reflexBody(15, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.adminTextPrimary)
            }

            HStack(alignment: .firstTextBaseline) {
                AdminStatusCaps(
                    text: statusCapsText,
                    color: AdminOrderStatusStyle.color(for: order.status)
                )

                if order.hasPreorderItems {
                    AdminStatusCaps(
                        text: AdminOrderFlow.preorderLabel,
                        color: .adminTextSecondary
                    )
                }

                Spacer()

                Text(ageText)
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Text(metaText)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)
                .lineLimit(1)

            if let nextStep, let onAdvance {
                if isBlockedByUnpaidQPay {
                    Text(AdminOrderFlow.unpaidQPayReason)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminRed)
                        .padding(.top, Spacing.xs)
                } else {
                    Button {
                        onAdvance(nextStep.status)
                    } label: {
                        HStack(spacing: Spacing.xs) {
                            if isUpdating {
                                ProgressView()
                                    .tint(.adminOnAccent)
                                    .controlSize(.small)
                            }
                            Text(nextStep.title)
                                .font(.reflexBody(12.5, weight: .bold))
                                .tracking(1)
                        }
                        .foregroundColor(.adminOnAccent)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 42)
                        .background(Color.adminAccent)
                    }
                    // Borderless keeps the button's taps separate from the
                    // row's navigation tap inside List.
                    .buttonStyle(.borderless)
                    .disabled(isUpdating)
                    .padding(.top, Spacing.xs)
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .padding(.leading, Spacing.screenPadding)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(AdminOrderStatusStyle.spineColor(for: order.status))
                .frame(width: 3)
                .padding(.vertical, 2)
        }
    }
}

#Preview {
    NavigationStack {
        AdminOrderListView()
            .environment(AdminAppState())
    }
}
