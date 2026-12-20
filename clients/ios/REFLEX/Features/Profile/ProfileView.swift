import SwiftUI
import REFLEXCore

struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @State private var appeared = false
    @State private var showAuthSheet = false
    @State private var showOrders = false
    @State private var showDebugOrder = false
    @State private var showDebugFavorites = false
    @State private var showDebugSettings = false
    @State private var showDebugAddress = false
    @State private var notificationService = NotificationService.shared
    @State private var stockAlerts = StockAlertService.shared
    private var catalog = ProductService.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    // Mock rhythm: header (12pt under the title), then the
                    // full-bleed hairline row runs — no extra gaps.
                    VStack(spacing: 0) {
                        // Mock .hdr: the signed-in name (or Профайл) heavy left.
                        ScreenHeader(title: profileTitle)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : -20)

                        if !appState.isAuthenticated {
                            LoginPromptHeader(onLogin: { showAuthSheet = true })
                                .opacity(appeared ? 1 : 0)
                        }

                        // Menu Sections - all available without login
                        // Mock's first rows carry no section label.
                        ProfileMenuSection(title: nil, items: myMenuItems)

                        // Mock "Мэдэгдэл хүлээж буй": stock alerts the
                        // user armed, plus recently arrived ones.
                        if !stockAlertLines.isEmpty {
                            StockAlertsSection(lines: stockAlertLines)
                        }

                        // Mock's tail rows: Хаяг, Тохиргоо. Everything
                        // else (мэдэгдэл, тусламж, төрх, устгах) lives
                        // inside Тохиргоо — Irmuun's call, 2026-09-13.
                        // 12pt off the previous run, no top hairline (mock
                        // .lrow margin-top:10px with only bottom borders).
                        ProfileMenuSection(title: nil, items: [
                            ProfileMenuItem(icon: "mappin", title: "Хаяг", destination: AnyView(AddressView())),
                            ProfileMenuItem(icon: "gearshape", title: "Тохиргоо", destination: AnyView(SettingsView())),
                        ], showsTopHairline: false)
                        .padding(.top, 12)

                        // Sign out row (only when logged in) — contiguous
                        // with Тохиргоо in the mock, no gap.
                        if appState.isAuthenticated {
                            SignOutButton {
                                Task {
                                    if await AuthService.shared.signOut() {
                                        appState.onUserLogout()
                                    } else {
                                        appState.showToast("Гарах үед мэдэгдлийн бүртгэл салсангүй. Интернэтээ шалгаад дахин оролдоно уу.", type: .error)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, Spacing.md)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                AnalyticsService.trackScreen("Profile")
                withAnimation(.reflexSpring.delay(0.1)) {
                    appeared = true
                }
                handlePendingOrderNavigation()
                #if DEBUG
                if DebugFlags.fakeOrder, appState.orders.isEmpty {
                    // Seed the demo so the Захиалгууд row carries the mock's
                    // inline "· #24081 хүргэлтэнд".
                    appState.orders = [.reflexDemo]
                }
                if DebugFlags.fakeOrder, DebugFlags.openOrder {
                    showDebugOrder = true
                }
                if DebugFlags.openFavorites {
                    showDebugFavorites = true
                }
                if DebugFlags.openSettings { showDebugSettings = true }
                if DebugFlags.openAddress { showDebugAddress = true }
                if DebugFlags.openOrders { showOrders = true }
                if DebugFlags.openAuth { showAuthSheet = true }
                #endif
                if appState.isAuthenticated, appState.currentUser?.hasAdminAppAccess == true {
                    Task {
                        await notificationService.refreshInAppNotifications()
                    }
                }
            }
            .task {
                await loadStockAlerts()
            }
            .sheet(isPresented: $showAuthSheet) {
                AuthView()
                    .environment(appState)
            }
            .navigationDestination(isPresented: $showOrders) {
                OrderLookupView()
            }
            .navigationDestination(isPresented: $showDebugOrder) {
                #if DEBUG
                OrderDetailView(order: .reflexDemo)
                #endif
            }
            .navigationDestination(isPresented: $showDebugFavorites) {
                #if DEBUG
                FavoritesView()
                #endif
            }
            .navigationDestination(isPresented: $showDebugSettings) {
                #if DEBUG
                SettingsView()
                #endif
            }
            .navigationDestination(isPresented: $showDebugAddress) {
                #if DEBUG
                AddressView()
                #endif
            }
            .onChange(of: appState.navigateToOrders) { _, _ in
                handlePendingOrderNavigation()
            }
        }
    }

    /// Mock header: the user's name (formatted phone when no name is
    /// stored); Профайл while signed out.
    private var profileTitle: String {
        guard appState.isAuthenticated else { return "Профайл" }
        if let name = appState.currentUser?.fullName, !name.isEmpty {
            return name
        }
        guard let phone = appState.currentUser?.phone else { return "Профайл" }
        let cleaned = phone.replacingOccurrences(of: "+976", with: "")
        if cleaned.count == 8 {
            return "\(cleaned.prefix(4)) \(cleaned.suffix(4))"
        }
        return phone
    }

    /// Mock alert rows: armed alerts first, then arrived ones. Ids the
    /// catalog can't resolve are dropped rather than shown raw.
    private var stockAlertLines: [StockAlertLine] {
        let products = catalog.products

        if DebugFlags.fakeAlerts, products.count >= 2 {
            return [
                StockAlertLine(id: "fake-armed", product: products[0], size: "M", isArrived: false, arrivedAt: nil),
                StockAlertLine(id: "fake-arrived", product: products[1], size: "L", isArrived: true, arrivedAt: Date()),
            ]
        }

        func resolve(_ id: String) -> Product? {
            products.first { $0.sourceId == id }
        }

        let armed = stockAlerts.activeAlertKeys.sorted().compactMap { key -> StockAlertLine? in
            let parts = key.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let product = resolve(String(parts[0])) else { return nil }
            return StockAlertLine(id: key, product: product, size: String(parts[1]), isArrived: false, arrivedAt: nil)
        }
        let arrived = stockAlerts.triggeredAlerts.compactMap { alert -> StockAlertLine? in
            guard let product = resolve(alert.productId) else { return nil }
            return StockAlertLine(
                id: "\(alert.productId)|\(alert.size)|arrived",
                product: product,
                size: alert.size,
                isArrived: true,
                arrivedAt: alert.triggeredAt
            )
        }
        return armed + arrived
    }

    /// The alert rows need product names, which cost the full catalog fetch,
    /// so only pay for it when there are alerts to show.
    private func loadStockAlerts() async {
        if DebugFlags.fakeAlerts {
            await catalog.fetchProducts()
            return
        }
        guard appState.isAuthenticated else { return }
        await stockAlerts.hydrate()
        if !stockAlerts.activeAlertKeys.isEmpty || !stockAlerts.triggeredAlerts.isEmpty {
            await catalog.fetchProducts()
        }
    }

    /// Mock .lrow: "Захиалгууд · #24081 хүргэлтэнд" — the latest live order
    /// rides inline in quiet gray.
    private var latestOrderSubtitle: String? {
        let active = appState.orders
            .filter {
                !$0.isArchived
                    && $0.status != .delivered
                    && $0.status != .cancelled
                    && $0.paymentStatus != .expired
            }
            .max { $0.createdAt < $1.createdAt }
        guard let active else { return nil }
        // Delivery keeps its short shipped label; pickup uses its own status.
        let status = active.status == .shipped && !active.isPickup
            ? "хүргэлтэнд"
            : active.status.displayName(isPickup: active.isPickup).lowercased()
        return "#\(active.shortDisplayId) \(status)"
    }

    private var myMenuItems: [ProfileMenuItem] {
        var items = [
            ProfileMenuItem(
                icon: "bag",
                title: "Захиалгууд",
                subtitle: latestOrderSubtitle,
                destination: AnyView(OrderLookupView()),
                onTap: {
                    appState.clearUnreadOrderUpdates()
                }
            ),
        ]

        if appState.currentUser?.hasAdminAppAccess == true {
            items.append(
                ProfileMenuItem(
                    icon: "bell.badge.fill",
                    title: "Шинэ захиалга",
                    subtitle: notificationService.unreadAdminNewOrderCount > 0
                        ? "Шинэ захиалга байна. Нээж шалгана уу."
                        : nil,
                    badge: notificationService.unreadAdminNewOrderCount,
                    destination: AnyView(AdminOrderAlertsView())
                )
            )
        }

        items.append(
            ProfileMenuItem(
                icon: "bookmark.fill", // hearts removed in v2.1
                title: "Хадгалсан", // mock shows the bare row, no count
                destination: AnyView(FavoritesView())
            )
        )

        return items
    }

    private func handlePendingOrderNavigation() {
        guard appState.navigateToOrders else { return }
        appState.clearUnreadOrderUpdates()
        showOrders = true
        appState.navigateToOrders = false
    }

}

#Preview {
    ProfileView()
        .environment(AppState())
}
