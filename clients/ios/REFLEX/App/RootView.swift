import SwiftUI
import REFLEXCore
import UIKit

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    private var networkMonitor = NetworkMonitor.shared
    private let pendingCustomerPayloadKey = "pending_customer_notification_payload"
    private let pendingOrderNotificationKey = "pending_order_notification_id"
    @State private var isShowingLaunchCover = false
    @State private var hasBecomeActive = false

    var body: some View {
        @Bindable var appState = appState

        ZStack {
            // Main content
            if !appState.isShowingSplash {
                MainTabView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }

            // Splash screen overlay
            if appState.isShowingSplash || isShowingLaunchCover {
                Group {
                    if appState.isShowingSplash {
                        SplashView()
                    } else {
                        LaunchCoverView()
                    }
                }
                    .transition(.opacity)
            }

            // Forced-update gate sits above everything and cannot be dismissed.
            if appState.updateRequired {
                UpdateRequiredView()
                    .transition(.opacity)
            }
        }
        .animation(.reflexSmooth, value: appState.isShowingSplash)
        .animation(.easeOut(duration: 0.2), value: isShowingLaunchCover)
        .toast($appState.currentToast)
        .offlineBanner(isOffline: !networkMonitor.isConnected)
        .onAppear {
            appState.syncUnreadOrderUpdatesFromStorage()
            consumePendingOrderNotification()
            consumePendingCustomerNotification()
            updateLaunchCover(for: scenePhase)
        }
        .onChange(of: scenePhase) { _, phase in
            updateLaunchCover(for: phase)
            if phase == .active {
                // Refresh the home payload after the app returns from
                // background, so users don't see stale catalog data after
                // switching apps. The call self-rate-limits to once per 60s.
                ProductService.shared.refreshHomeIfStale()
            }
        }
        .onChange(of: appState.isShowingSplash) { _, isShowingSplash in
            if isShowingSplash {
                isShowingLaunchCover = true
            } else {
                updateLaunchCover(for: scenePhase)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            appState.syncUnreadOrderUpdatesFromStorage()
            consumePendingOrderNotification()
            consumePendingCustomerNotification()
            guard appState.isAuthenticated else { return }
            Task {
                await NotificationService.shared.syncMessagingToken()
                if appState.currentUser?.hasAdminAppAccess == true {
                    await NotificationService.shared.registerAdminDeviceInstallationIfAllowed()
                    await NotificationService.shared.refreshInAppNotifications()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .didReceiveOrderUpdate)) { _ in
            appState.markUnreadOrderUpdates()
        }
        .onReceive(NotificationCenter.default.publisher(for: .customerNotificationTapped)) { _ in
            consumePendingCustomerNotification()
        }
        .onReceive(NotificationCenter.default.publisher(for: .deepLinkToHome)) { _ in
            appState.navigateToHome()
        }
        // Handle deep link to product
        .onReceive(NotificationCenter.default.publisher(for: .deepLinkToProduct)) { notification in
            if let productId = notification.userInfo?["productId"] as? String {
                appState.navigateToProductId = productId
                appState.selectedTab = .shop
            }
        }
        // Handle deep link to category
        .onReceive(NotificationCenter.default.publisher(for: .deepLinkToCategory)) { notification in
            if let categoryId = notification.userInfo?["categoryId"] as? String {
                appState.navigateToShop(categoryId: categoryId)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deepLinkToCollection)) { notification in
            if let sectionId = notification.userInfo?["sectionId"] as? String {
                appState.navigateToCollectionId = sectionId
                appState.selectedTab = .home
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deepLinkToOrders)) { notification in
            UserDefaults.standard.removeObject(forKey: pendingOrderNotificationKey)
            appState.pendingOrderNavigation = nil
            if let orderId = notification.userInfo?["orderId"] as? String,
               !orderId.isEmpty,
               orderId != "orders" {
                appState.pendingOrderNavigation = orderId
            }
            appState.selectedTab = .profile
            appState.navigateToOrders = true
        }
    }

    private func consumePendingCustomerNotification() {
        guard let payload = UserDefaults.standard.dictionary(forKey: pendingCustomerPayloadKey) as? [String: String] else { return }
        UserDefaults.standard.removeObject(forKey: pendingCustomerPayloadKey)
        guard let route = CustomerDeepLink(notificationPayload: payload) else { return }
        switch route {
        case .home:
            appState.navigateToHome()
            ProductService.shared.refreshHomeIfStale()
        case .product(let id):
            appState.navigateToProductId = id
            appState.selectedTab = .shop
        case .category(let id):
            appState.navigateToShop(categoryId: id)
        case .collection(let id):
            appState.navigateToCollectionId = id
            appState.selectedTab = .home
        case .orders(let id):
            UserDefaults.standard.removeObject(forKey: pendingOrderNotificationKey)
            appState.pendingOrderNavigation = id
            appState.selectedTab = .profile
            appState.navigateToOrders = true
        }
    }

    private func consumePendingOrderNotification() {
        guard let pendingOrderId = UserDefaults.standard.string(forKey: pendingOrderNotificationKey),
              !pendingOrderId.isEmpty else {
            return
        }
        UserDefaults.standard.removeObject(forKey: pendingOrderNotificationKey)
        appState.pendingOrderNavigation = pendingOrderId == "orders" ? nil : pendingOrderId
        appState.selectedTab = .profile
        appState.navigateToOrders = true
    }

    private func updateLaunchCover(for phase: ScenePhase) {
        switch phase {
        case .active:
            hasBecomeActive = true
            if appState.isShowingSplash {
                isShowingLaunchCover = true
            } else {
                isShowingLaunchCover = false
            }
        case .inactive:
            isShowingLaunchCover = hasBecomeActive
        case .background:
            isShowingLaunchCover = true
        @unknown default:
            isShowingLaunchCover = true
        }
    }
}

#Preview {
    RootView()
        .environment(AppState())
}
