import SwiftUI
import REFLEXCore

struct OrderHistoryView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            if appState.orders.isEmpty {
                VStack(spacing: Spacing.md) {
                    Image(systemName: "bag")
                        .font(.system(size: 48, weight: .light))
                        .foregroundColor(.reflexGray)

                    Text("Захиалга байхгүй")
                        .font(.reflexBody(16, weight: .medium))
                        .foregroundColor(.textPrimary)

                    Text("Захиалга өгсний дараа энд харагдана")
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: Spacing.md) {
                        ForEach(appState.orders) { order in
                            NavigationLink(destination: OrderDetailView(order: order)) {
                                OrderCard(order: order)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(Spacing.screenPadding)
                }
            }
        }
        .navigationTitle("Захиалгууд")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: Spacing.tabBarHeight + Spacing.md)
        }
    }
}

struct OrderCard: View {
    let order: Order

    private var formattedOrderDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "mn_MN")
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: order.createdAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("#\(order.shortDisplayId)")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.textSecondary)

                    OrderFulfillmentBadge(order: order)
                }

                Spacer()

                Text(order.status.displayName(isPickup: order.isPickup))
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(order.status == .cancelled ? .white : .onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(order.status == .cancelled ? Color.destructive : Color.accent))
            }

            Divider()

            ForEach(order.items, id: \.productId) { item in
                HStack {
                    Text(item.productName)
                        .font(.reflexBody(14))
                        .foregroundColor(.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Text("×\(item.quantity)")
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)
                }
            }

            Divider()

            HStack {
                Text(formattedOrderDate)
                    .font(.reflexBody(12))
                    .foregroundColor(.textSecondary)

                Spacer()

                Text(order.total.formattedAsMoney)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.textPrimary)
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.backgroundSecondary)
        )
    }
}
