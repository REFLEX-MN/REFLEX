import SwiftUI
import REFLEXCore

struct AdminRootView: View {
    @Environment(AdminAppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    private var remoteConfig = RemoteConfigService.shared

    var body: some View {
        @Bindable var appState = appState

        ZStack {
            Group {
                if appState.isLoading {
                    ProgressView("Ачааллаж байна...")
                } else if appState.isAppReviewDemoEnabled {
                    AdminAppReviewDemoView()
                } else if !appState.isAuthenticated {
                    AdminLoginView()
                } else if !appState.isPINSetup {
                    PINSetupView()
                } else if !appState.isPINVerified {
                    PINEntryView()
                } else {
                    AdminTabView()
                }
            }

            if remoteConfig.adminUpdateRequired {
                AdminUpdateRequiredView()
            }
        }
        .task {
            await remoteConfig.refreshAdminVersionGate()
        }
        .animation(.default, value: appState.isAuthenticated)
        .animation(.default, value: appState.isAppReviewDemoEnabled)
        .animation(.default, value: appState.isPINVerified)
        .toast($appState.toast)
        .adminOrderNotificationSheet()
        .task { await appState.bootstrap() }
        .onAppear {
            AdminNotificationRouter.appState = appState
        }
        .onReceive(NotificationCenter.default.publisher(for: .adminDeviceTokenDidRegister)) { _ in
            appState.handleDeviceTokenRegistered()
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceInstallationDidRegister)) { notification in
            let appId = notification.userInfo?["appId"] as? String
            guard appId == "org.example.REFLEXAdmin" else { return }
            appState.handleDeviceTokenRegistered()
        }
        .onChange(of: appState.isPINVerified) { _, isVerified in
            guard isVerified else { return }
            appState.consumePendingOrderNotification()
            appState.refreshPushRegistration()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await remoteConfig.refreshAdminVersionGate()
            }
            guard appState.isAuthenticated, appState.isPINVerified else { return }
            appState.refreshPushRegistration()
        }
    }
}

struct AdminTabView: View {
    @Environment(AdminAppState.self) private var appState

    // Orders lead: they are the daily job. Dashboard, users and the other
    // admin tools live under the "Цэс" (menu) tab, which shows workers only
    // the catalog rows. Борлуулалт (manual sales) follows orders for admins
    // and for workers an admin allowed to record sales.
    private var availableTabs: [AdminTab] {
        var tabs: [AdminTab] = appState.currentUser?.role.canManageCatalog == true
            ? [.orders, .products, .home, .operations]
            : [.orders, .products]
        if appState.currentUser?.canRecordSales == true {
            tabs.insert(.sales, at: 1)
        }
        return tabs
    }

    var body: some View {
        @Bindable var appState = appState

        TabView(selection: $appState.selectedTab) {
            if availableTabs.contains(.orders) {
                NavigationStack {
                    AdminOrderListView()
                }
                    .tabItem {
                        Label(AdminTab.orders.rawValue, systemImage: AdminTab.orders.icon)
                    }
                    .tag(AdminTab.orders)
            }

            if availableTabs.contains(.sales) {
                NavigationStack {
                    AdminSalesView()
                }
                    .tabItem {
                        Label(AdminTab.sales.rawValue, systemImage: AdminTab.sales.icon)
                    }
                    .tag(AdminTab.sales)
            }

            if availableTabs.contains(.products) {
                NavigationStack {
                    AdminProductListView()
                }
                    .tabItem {
                        Label(AdminTab.products.rawValue, systemImage: AdminTab.products.icon)
                    }
                    .tag(AdminTab.products)
            }

            if availableTabs.contains(.home) {
                NavigationStack {
                    AdminHomeConfigView()
                }
                    .tabItem {
                        Label(AdminTab.home.rawValue, systemImage: AdminTab.home.icon)
                    }
                    .tag(AdminTab.home)
            }

            if availableTabs.contains(.operations) {
                NavigationStack {
                    AdminOperationsView()
                }
                    .tabItem {
                        Label(AdminTab.operations.rawValue, systemImage: AdminTab.operations.icon)
                    }
                    .tag(AdminTab.operations)
            }
        }
        .tint(.adminTextPrimary)
        .onAppear {
            if !availableTabs.contains(appState.selectedTab) {
                appState.selectedTab = availableTabs.first ?? .orders
            }
        }
        .onChange(of: appState.currentUser?.role) { _, _ in
            if !availableTabs.contains(appState.selectedTab) {
                appState.selectedTab = availableTabs.first ?? .orders
            }
        }
        .onAppear {
            appState.consumePendingOrderNotification()
            appState.refreshPushRegistration()
        }
    }
}
