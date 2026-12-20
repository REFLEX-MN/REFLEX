import UIKit
import UserNotifications
import AVFoundation
import FirebaseCore
import FirebaseAuth
import FirebaseMessaging
import REFLEXCore

private enum NotificationRoutingStorage {
    static let pendingCustomerPayloadKey = "pending_customer_notification_payload"
    static let pendingOrderIdKey = "pending_order_notification_id"
    static let unreadOrderUpdatesKey = "has_unread_order_updates"
}

class AppDelegate: NSObject, UIApplicationDelegate {
    private var hasFinishedLaunchSetup = false

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard !QARuntime.isUnitTesting else { return true }
        // Install the shared cache before Home creates its first URLSession task.
        URLCache.shared = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            diskPath: "reflex-urlcache"
        )

        // Notification routing must be ready during launch. Heavier service
        // setup runs after the first Home frame is visible.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func finishLaunchSetup() {
        guard !QARuntime.isUnitTesting else { return }
        guard !hasFinishedLaunchSetup else { return }
        hasFinishedLaunchSetup = true

        configureVideoAudio()

        FirebaseConfig.configureIfNeeded()

        // Keep Firebase Messaging token registration in sync with APNs and auth state
        guard !QARuntime.suppressesExternalServices else { return }
        Messaging.messaging().delegate = self
    }

    private func configureVideoAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
    }

    // MARK: - Remote Notification Registration

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        // Pass device token to Firebase Auth (for phone auth)
        guard !QARuntime.suppressesExternalServices else { return }
        FirebaseConfig.setAuthAPNSToken(deviceToken)

        // Bridge APNs to FCM so Firebase Messaging can mint a routable token
        Messaging.messaging().setAPNSToken(deviceToken, type: FirebaseConfig.messagingAPNSTokenType)

        Task {
            await NotificationService.shared.handleAPNsDeviceToken(deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Remote notification registration failed
    }

    // MARK: - Handle Remote Notification (Background/Terminated)

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard !QARuntime.suppressesExternalServices else {
            completionHandler(.noData)
            return
        }
        finishLaunchSetup()

        // Let Firebase Auth handle its notifications (for phone auth verification)
        if Auth.auth().canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }

        // Handle other notifications
        Task {
            if isOrderUpdateNotification(userInfo) {
                markUnreadOrderUpdates()
            }
            completionHandler(.newData)
        }
    }

    // MARK: - Handle URL (for reCAPTCHA and deep links)

    /// Single entry point for every incoming URL. Under the SwiftUI App
    /// lifecycle the UIApplicationDelegate URL methods below are never
    /// called, so REFLEXApp forwards URLs here via .onOpenURL /
    /// .onContinueUserActivity.
    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        if handleCustomerDeepLink(url) { return true }
        finishLaunchSetup()

        // Handle Firebase Auth (reCAPTCHA)
        if !QARuntime.suppressesExternalServices, FirebaseConfig.auth.canHandle(url) {
            return true
        }

        return false
    }

    func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        handleIncomingURL(url)
    }

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else {
            return false
        }

        return handleIncomingURL(url)
    }

    private func handleCustomerDeepLink(_ url: URL) -> Bool {
        guard let route = CustomerDeepLink(url: url) else { return false }
        switch route {
        case .home:
            NotificationCenter.default.post(name: .deepLinkToHome, object: nil)
        case .product(let productId):
            NotificationCenter.default.post(
                name: .deepLinkToProduct,
                object: nil,
                userInfo: ["productId": productId]
            )
        case .category(let categoryId):
            NotificationCenter.default.post(
                name: .deepLinkToCategory,
                object: nil,
                userInfo: ["categoryId": categoryId]
            )
        case .collection(let sectionId):
            NotificationCenter.default.post(
                name: .deepLinkToCollection,
                object: nil,
                userInfo: ["sectionId": sectionId]
            )
        case .orders(let orderId):
            UserDefaults.standard.set(orderId ?? "orders", forKey: NotificationRoutingStorage.pendingOrderIdKey)
            NotificationCenter.default.post(
                name: .deepLinkToOrders,
                object: nil,
                userInfo: orderId.map { ["orderId": $0] }
            )
        }
        return true
    }
}

// MARK: - Deep Link Notification Names
extension Notification.Name {
    static let deepLinkToHome = Notification.Name("deepLinkToHome")
    static let customerNotificationTapped = Notification.Name("customerNotificationTapped")
    static let deepLinkToProduct = Notification.Name("deepLinkToProduct")
    static let deepLinkToCategory = Notification.Name("deepLinkToCategory")
    static let deepLinkToCollection = Notification.Name("deepLinkToCollection")
    static let deepLinkToOrders = Notification.Name("deepLinkToOrders")
}

// MARK: - UNUserNotificationCenterDelegate

extension AppDelegate: UNUserNotificationCenterDelegate {

    // Called when notification is received while app is in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let userInfo = notification.request.content.userInfo
        if isOrderUpdateNotification(userInfo) {
            markUnreadOrderUpdates()
        }
        // Show notification even when app is in foreground
        return [.banner, .badge, .sound]
    }

    // Called when user taps on notification
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo

        let payload = userInfo.reduce(into: [String: String]()) { result, entry in
            if let key = entry.key as? String, let value = entry.value as? String {
                result[key] = value
            }
        }
        if let route = CustomerDeepLink(notificationPayload: payload) {
            await MainActor.run {
                if case .orders = route { markUnreadOrderUpdates() }
                // RootView consumes this even when the tap launches a terminated app.
                UserDefaults.standard.set(payload, forKey: NotificationRoutingStorage.pendingCustomerPayloadKey)
                NotificationCenter.default.post(name: .customerNotificationTapped, object: nil)
            }
            return
        }

        let type = payload["type"] ?? payload["notification_type"]
        guard type == NotificationType.adminNewOrder.rawValue else { return }
        await MainActor.run {
            let orderId = payload["order_id"] ?? payload["orderId"]
            let deepLink = payload["deepLink"] ?? payload["deep_link"]
                ?? orderId.flatMap { $0.isEmpty ? nil : "reflex-admin://orders/\($0)" }
            if let deepLink, let url = URL(string: deepLink) {
                UIApplication.shared.open(url, options: [:]) { accepted in
                    if !accepted {
                        UserDefaults.standard.set(orderId ?? "orders", forKey: "pending_admin_order_notification_id")
                    }
                }
            }
        }
    }

    private func isOrderUpdateNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        let typeString = (userInfo["type"] as? String) ?? (userInfo["notification_type"] as? String)
        return typeString == NotificationType.orderUpdate.rawValue
    }

    private func markUnreadOrderUpdates() {
        UserDefaults.standard.set(true, forKey: NotificationRoutingStorage.unreadOrderUpdatesKey)
        Task { @MainActor in
            NotificationCenter.default.post(name: .didReceiveOrderUpdate, object: nil)
        }
    }
}

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard !QARuntime.suppressesExternalServices else { return }
        guard let fcmToken, !fcmToken.isEmpty else { return }

        Task {
            await NotificationService.shared.registerDeviceToken(fcmToken)
        }
    }
}
