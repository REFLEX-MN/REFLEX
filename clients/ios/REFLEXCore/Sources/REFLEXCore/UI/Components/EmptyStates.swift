import SwiftUI

// MARK: - Empty State Type
public enum EmptyStateType {
    case cart
    case favorites
    case orders
    case search
    case notifications
    case generic

    public var icon: String {
        switch self {
        case .cart: return "bag"
        case .favorites: return "heart"
        case .orders: return "shippingbox"
        case .search: return "magnifyingglass"
        case .notifications: return "bell"
        case .generic: return "tray"
        }
    }

    public var title: String {
        switch self {
        case .cart: return "Таны сагс хоосон байна"
        case .favorites: return "Таалагдсан бүтээгдэхүүн байхгүй"
        case .orders: return "Захиалга байхгүй"
        case .search: return "Үр дүн олдсонгүй"
        case .notifications: return "Мэдэгдэл байхгүй"
        case .generic: return "Одоогоор хоосон байна"
        }
    }

    public var subtitle: String {
        switch self {
        case .cart: return "Бүтээгдэхүүн нэмээд худалдан авалтаа эхлүүлээрэй"
        case .favorites: return "Барааны дэлгэрэнгүйгээс Хадгалах дарж хадгалаарай"
        case .orders: return "Захиалга өгсний дараа энд харагдана"
        case .search: return "Өөр түлхүүр үгээр хайж үзнэ үү"
        case .notifications: return "Шинэ мэдэгдэл ирэхэд энд харагдана"
        case .generic: return "Одоогоор юу ч алга"
        }
    }

    // Monochrome empty states (v2.1): no colored illustration chrome.
    public var accentColor: Color {
        .reflexGray
    }
}

// MARK: - Empty State View
/// Improved empty state with animated illustration
public struct EmptyStateView: View {
    public let type: EmptyStateType
    public var actionTitle: String? = nil
    public var action: (() -> Void)? = nil

    @State private var appeared = false
    @State private var iconBounce = false

    public var body: some View {
        VStack(spacing: Spacing.xl) {
            // Animated Icon
            ZStack {
                // Background circles
                Circle()
                    .fill(type.accentColor.opacity(0.1))
                    .frame(width: 140, height: 140)
                    .scaleEffect(appeared ? 1 : 0.5)

                Circle()
                    .fill(type.accentColor.opacity(0.05))
                    .frame(width: 180, height: 180)
                    .scaleEffect(appeared ? 1 : 0.3)

                // Main icon
                Image(systemName: type.icon)
                    .font(.system(size: 56, weight: .light))
                    .foregroundColor(type.accentColor)
                    .scaleEffect(iconBounce ? 1.1 : 1.0)
                    .offset(y: iconBounce ? -5 : 0)
            }
            .opacity(appeared ? 1 : 0)
            .animation(.spring(response: 0.6, dampingFraction: 0.7), value: appeared)

            // Text content
            VStack(spacing: Spacing.sm) {
                Text(type.title)
                    .font(.reflexDisplay(24, weight: .bold))
                    .foregroundColor(.textPrimary)

                Text(type.subtitle)
                    .font(.reflexBody(15))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.lg)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)
            .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1), value: appeared)

            // Action button
            if let actionTitle = actionTitle, let action = action {
                Button(action: {
                    Haptics.medium()
                    action()
                }) {
                    Text(actionTitle)
                        .font(.buttonText)
                        .tracking(2)
                        .foregroundColor(.onAccent)
                        .padding(.horizontal, Spacing.xl)
                        .padding(.vertical, Spacing.md)
                        .background(
                            Capsule()
                                .fill(Color.accent)
                        )
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)
                .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.2), value: appeared)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            appeared = true

            // Subtle bounce animation on icon
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true).delay(0.5)) {
                iconBounce = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(type.title). \(type.subtitle)")
    }
}

// MARK: - Empty Notifications View
public struct EmptyNotificationsView: View {
    public var body: some View {
        EmptyStateView(type: .notifications)
    }
}

// MARK: - Preview
#Preview("Empty States") {
    TabView {
        EmptyStateView(type: .cart, actionTitle: "ДЭЛГҮҮР ҮЗЭХ") {}
            .tabItem { Text("Cart") }

        EmptyStateView(type: .favorites, actionTitle: "БҮТЭЭГДЭХҮҮН ҮЗЭХ") {}
            .tabItem { Text("Favorites") }

        EmptyStateView(type: .orders, actionTitle: "ЗАХИАЛГА ӨГӨХ") {}
            .tabItem { Text("Orders") }

        EmptyStateView(type: .search)
            .tabItem { Text("Search") }

        EmptyStateView(type: .notifications)
            .tabItem { Text("Notifications") }
    }
}
