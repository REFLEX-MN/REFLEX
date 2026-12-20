import SwiftUI
import REFLEXCore

struct AdminAppReviewDemoView: View {
    @Environment(AdminAppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        TabView(selection: $appState.selectedTab) {
            NavigationStack {
                AdminReviewDashboardScreen()
            }
            .tabItem {
                Label(AdminTab.dashboard.rawValue, systemImage: AdminTab.dashboard.icon)
            }
            .tag(AdminTab.dashboard)

            NavigationStack {
                AdminReviewOrdersScreen()
            }
            .tabItem {
                Label(AdminTab.orders.rawValue, systemImage: AdminTab.orders.icon)
            }
            .tag(AdminTab.orders)

            NavigationStack {
                AdminReviewProductsScreen()
            }
            .tabItem {
                Label(AdminTab.products.rawValue, systemImage: AdminTab.products.icon)
            }
            .tag(AdminTab.products)

            NavigationStack {
                AdminReviewUsersScreen()
            }
            .tabItem {
                Label(AdminTab.users.rawValue, systemImage: AdminTab.users.icon)
            }
            .tag(AdminTab.users)

            NavigationStack {
                AdminReviewOperationsScreen()
            }
            .tabItem {
                Label(AdminTab.operations.rawValue, systemImage: AdminTab.operations.icon)
            }
            .tag(AdminTab.operations)
        }
        .tint(.adminRed)
        .safeAreaInset(edge: .top) {
            AdminReviewDemoBanner()
        }
    }
}

private struct AdminReviewDashboardScreen: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                DemoPanel(
                    title: "Review Coverage",
                    subtitle: "This review build exposes the admin areas Apple asked us to verify."
                ) {
                    VStack(spacing: Spacing.sm) {
                        DemoCoverageRow(
                            icon: "lock.open.display",
                            title: "Review Sandbox Login",
                            subtitle: "App Review signs in through Firebase phone OTP, then receives isolated sample data instead of production backend data."
                        )
                        DemoCoverageRow(
                            icon: "square.grid.2x2.fill",
                            title: "Dashboard, Orders, Products, Users, Operations",
                            subtitle: "Use the tabs below to inspect the app's main admin surfaces."
                        )
                        DemoCoverageRow(
                            icon: "tray.full.fill",
                            title: "Categories, Campaigns, Notifications, Reviews, Feedback, Config, Audit",
                            subtitle: "These internal-only workspaces are summarized in the dashboard and operations tabs."
                        )
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Spacing.md) {
                    DemoMetricCard(title: "Orders Today", value: "48", subtitle: "+12% vs yesterday", accent: .blue)
                    DemoMetricCard(title: "Revenue", value: "₮3.8M", subtitle: "Confirmed and delivered", accent: .adminSuccess)
                    DemoMetricCard(title: "Pending Reviews", value: "16", subtitle: "Needs moderation", accent: .adminAmber)
                    DemoMetricCard(title: "Push Reach", value: "92%", subtitle: "Active device coverage", accent: .purple)
                }

                DemoPanel(title: "Workspace Shortcuts", subtitle: "Representative tools available to approved REFLEX operators.") {
                    VStack(spacing: Spacing.sm) {
                        DemoShortcutRow(icon: "square.grid.2x2.fill", title: "Categories", subtitle: "Manage catalog structure and ordering")
                        DemoShortcutRow(icon: "megaphone.fill", title: "Campaigns", subtitle: "Update hero content and promotions")
                        DemoShortcutRow(icon: "bell.fill", title: "Notifications", subtitle: "Compose push and inbox announcements")
                        DemoShortcutRow(icon: "clock.arrow.circlepath", title: "Audit Logs", subtitle: "Review admin change history")
                    }
                }

                DemoPanel(title: "Operational Snapshot", subtitle: "The review account is isolated from production backend data and uses representative sample data.") {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        DemoProgressRow(label: "Order Processing", value: "23 active", color: .blue, progress: 0.68)
                        DemoProgressRow(label: "Catalog Health", value: "97% in stock", color: .adminSuccess, progress: 0.97)
                        DemoProgressRow(label: "Delivery SLA", value: "89% on time", color: .adminAmber, progress: 0.89)
                    }
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.md)
        }
        .background(Color.adminBackground)
        .navigationTitle("Хяналт")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminReviewOrdersScreen: View {
    private let orders: [DemoOrder] = [
        DemoOrder(id: "RFX-1042", customer: "+976 9911 7190", items: "Oversized Hoodie x1, Cargo Pants x1", amount: "₮286,000", status: "Pending", color: .adminAmber, time: "22:04"),
        DemoOrder(id: "RFX-1041", customer: "+976 9192 9248", items: "Classic Tee x2", amount: "₮118,000", status: "Confirmed", color: .blue, time: "21:37"),
        DemoOrder(id: "RFX-1038", customer: "+976 9191 4846", items: "Leather Jacket x1", amount: "₮420,000", status: "Delivered", color: .adminSuccess, time: "19:12")
    ]

    var body: some View {
        List {
            Section {
                ForEach(orders) { order in
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        HStack {
                            Text(order.id)
                                .font(.reflexBody(13, weight: .semibold))
                                .foregroundColor(.adminTextPrimary)

                            Spacer()

                            Text(order.status)
                                .font(.reflexBody(10, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(order.color))
                        }

                        Text(order.items)
                            .font(.reflexBody(13))
                            .foregroundColor(.adminTextSecondary)

                        HStack {
                            Label(order.customer, systemImage: "phone")
                            Spacer()
                            Text(order.amount)
                            Text(order.time)
                                .foregroundColor(.adminTextSecondary)
                        }
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextPrimary)
                    }
                    .padding(.vertical, Spacing.xs)
                    .listRowBackground(Color.adminBackground)
                }
            } header: {
                Text("Representative order triage")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.adminBackground)
        .navigationTitle("Захиалгууд")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminReviewProductsScreen: View {
    private let products: [DemoProduct] = [
        DemoProduct(name: "Core Hoodie", sku: "HD-001", price: "₮148,000", status: "Featured", tint: .adminRed),
        DemoProduct(name: "Canvas Tote", sku: "BG-204", price: "₮64,000", status: "Low Stock", tint: .adminAmber),
        DemoProduct(name: "Studio Tee", sku: "TS-118", price: "₮59,000", status: "Active", tint: .adminSuccess)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                ForEach(products) { product in
                    HStack(spacing: Spacing.md) {
                        RoundedRectangle(cornerRadius: CornerRadius.large)
                            .fill(product.tint.opacity(0.12))
                            .frame(width: 84, height: 84)
                            .overlay {
                                Image(systemName: "tshirt.fill")
                                    .font(.reflexDisplay(28, weight: .medium))
                                    .foregroundColor(product.tint)
                            }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(product.name)
                                .font(.reflexBody(16, weight: .semibold))
                                .foregroundColor(.adminTextPrimary)
                            Text(product.sku)
                                .font(.reflexBody(12))
                                .foregroundColor(.adminTextSecondary)
                            Text(product.price)
                                .font(.reflexBody(14, weight: .semibold))
                                .foregroundColor(.adminTextPrimary)
                        }

                        Spacer()

                        Text(product.status)
                            .font(.reflexBody(11, weight: .semibold))
                            .foregroundColor(product.tint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(product.tint.opacity(0.12)))
                    }
                    .padding(Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.large)
                            .fill(Color.adminSurface)
                    )
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.md)
        }
        .background(Color.adminBackground)
        .navigationTitle("Бүтээгдэхүүн")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminReviewUsersScreen: View {
    private let users: [DemoUser] = [
        DemoUser(name: "Apple Review Sandbox", phone: "+976 99000001", role: "Admin", status: "Active"),
        DemoUser(name: "Operator North", phone: "+976 99000002", role: "Staff", status: "PIN Set"),
        DemoUser(name: "Operator South", phone: "+976 99000003", role: "Staff", status: "Notifications On")
    ]

    var body: some View {
        List {
            Section {
                    Text("The production app supports privileged operator roles. The review account is isolated from production data and includes representative Admin and Staff examples so App Review can verify both account types.")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
                    .padding(.vertical, Spacing.xs)
                    .listRowBackground(Color.adminBackground)
            } header: {
                Text("Role coverage")
            }

            Section {
                ForEach(users) { user in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(user.name)
                                .font(.reflexBody(15, weight: .semibold))
                                .foregroundColor(.adminTextPrimary)
                            Spacer()
                            Text(user.role)
                                .font(.reflexBody(11, weight: .semibold))
                                .foregroundColor(.adminRed)
                        }

                        Text(user.phone)
                            .font(.reflexBody(13))
                            .foregroundColor(.adminTextSecondary)

                        Text(user.status)
                            .font(.reflexBody(12))
                            .foregroundColor(.adminTextPrimary)
                    }
                    .padding(.vertical, Spacing.xs)
                    .listRowBackground(Color.adminBackground)
                }
            } header: {
                Text("Approved operator examples")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.adminBackground)
        .navigationTitle("Хэрэглэгч")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminReviewOperationsScreen: View {
    @Environment(AdminAppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                DemoPanel(
                    title: "Internal Workspace Coverage",
                    subtitle: "These are the additional operator tools included in the production admin app."
                ) {
                    VStack(spacing: Spacing.sm) {
                        DemoCoverageRow(icon: "square.grid.2x2.fill", title: "Categories", subtitle: "Storefront structure and merchandising controls")
                        DemoCoverageRow(icon: "megaphone.fill", title: "Campaigns", subtitle: "Homepage placements and promotional publishing")
                        DemoCoverageRow(icon: "bell.fill", title: "Notifications", subtitle: "Push and inbox messaging tools")
                        DemoCoverageRow(icon: "star.bubble.fill", title: "Reviews", subtitle: "Moderation and approval workflow")
                        DemoCoverageRow(icon: "tray.full.fill", title: "Feedback Inbox", subtitle: "Customer and operator feedback triage")
                        DemoCoverageRow(icon: "iphone.gen3", title: "Mobile App Config", subtitle: "Minimum version and force-update settings")
                        DemoCoverageRow(icon: "clock.arrow.circlepath", title: "Audit Logs", subtitle: "Admin history and payload tracking")
                    }
                }

                DemoPanel(title: "Comms & Moderation", subtitle: "These sandbox actions are interactive and do not call production services.") {
                    VStack(spacing: Spacing.sm) {
                        DemoActionRow(
                            icon: "bell.badge.fill",
                            title: "Send Notification",
                            subtitle: "Simulate push + inbox send"
                        ) {
                            appState.showToast("Demo notification sent to 124 recipients", type: .success)
                        }

                        DemoActionRow(
                            icon: "star.bubble.fill",
                            title: "Approve Review",
                            subtitle: "Simulate moderation approval"
                        ) {
                            appState.showToast("Demo review approved", type: .success)
                        }

                        DemoActionRow(
                            icon: "megaphone.fill",
                            title: "Publish Campaign",
                            subtitle: "Simulate homepage campaign update"
                        ) {
                            appState.showToast("Demo campaign published", type: .success)
                        }
                    }
                }

                DemoPanel(title: "Operational Tools", subtitle: "Representative internal-only tools included in the production app.") {
                    VStack(spacing: Spacing.sm) {
                        DemoShortcutRow(icon: "tray.full.fill", title: "Feedback Inbox", subtitle: "NPS, bugs, and operator requests")
                        DemoShortcutRow(icon: "iphone.gen3", title: "Mobile App Config", subtitle: "Minimum version and force update settings")
                        DemoShortcutRow(icon: "clock.arrow.circlepath", title: "Audit Logs", subtitle: "Track payloads and admin history")
                        DemoShortcutRow(icon: "square.grid.2x2.fill", title: "Categories", subtitle: "Reorder and curate storefront structure")
                    }
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.md)
        }
        .background(Color.adminBackground)
        .navigationTitle("Үйлдлүүд")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminReviewDemoBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            Image(systemName: "checkmark.shield.fill")
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.adminRed)

            VStack(alignment: .leading, spacing: 2) {
                Text("App Review Sandbox")
                    .font(.reflexBody(13, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                Text("Signed in with the Apple review test phone. This session uses isolated sample data and does not call production admin APIs.")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()
        }
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.vertical, Spacing.sm)
        .background(Color.adminSurface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.adminHairline)
                .frame(height: 1)
        }
    }
}

private struct DemoMetricCard: View {
    let title: String
    let value: String
    let subtitle: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Circle()
                .fill(accent.opacity(0.14))
                .frame(width: 32, height: 32)
                .overlay {
                    Circle()
                        .fill(accent)
                        .frame(width: 10, height: 10)
                }

            Text(value)
                .font(.reflexDisplay(24, weight: .medium))
                .foregroundColor(.adminTextPrimary)

            Text(title)
                .font(.reflexBody(13, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            Text(subtitle)
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.adminSurface)
        )
    }
}

private struct DemoPanel<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.reflexBody(16, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                Text(subtitle)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            content
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.adminSurface)
        )
    }
}

private struct DemoShortcutRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: Spacing.md) {
            Image(systemName: icon)
                .font(.reflexBody(17, weight: .medium))
                .foregroundColor(.adminRed)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                Text(subtitle)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()
        }
    }
}

private struct DemoCoverageRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            Image(systemName: icon)
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(.adminRed)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                Text(subtitle)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()
        }
    }
}

private struct DemoActionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: icon)
                    .font(.reflexBody(18, weight: .medium))
                    .foregroundColor(.adminRed)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)
                    Text(subtitle)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.reflexBody(11, weight: .semibold))
                    .foregroundColor(.adminTextSecondary)
            }
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminBackground)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct DemoProgressRow: View {
    let label: String
    let value: String
    let color: Color
    let progress: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.reflexBody(13, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                Spacer()
                Text(value)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.adminHairline)
                    Capsule()
                        .fill(color)
                        .frame(width: proxy.size.width * progress)
                }
            }
            .frame(height: 8)
        }
    }
}

private struct DemoOrder: Identifiable {
    let id: String
    let customer: String
    let items: String
    let amount: String
    let status: String
    let color: Color
    let time: String
}

private struct DemoProduct: Identifiable {
    let id = UUID()
    let name: String
    let sku: String
    let price: String
    let status: String
    let tint: Color
}

private struct DemoUser: Identifiable {
    let id = UUID()
    let name: String
    let phone: String
    let role: String
    let status: String
}
