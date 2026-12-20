import SwiftUI
@_exported import REFLEXCore
import FirebaseCore
import FirebaseAuth
import FirebaseMessaging
import UserNotifications

@main
struct REFLEXAdminApp: App {
    @UIApplicationDelegateAdaptor(AdminAppDelegate.self) var delegate
    @State private var appState = AdminAppState()

    var body: some Scene {
        WindowGroup {
            if !QARuntime.isUnitTesting {
            AdminRootView()
                .environment(appState)
                // Гадаад төрх setting: Систем / Цайвар / Бараан. The customer
                // app stays forced dark; only the admin is themeable.
                .preferredColorScheme(appState.appearance.preferredColorScheme)
            }
        }
    }
}

class AdminAppDelegate: NSObject, UIApplicationDelegate {
    private var isRunningTests: Bool {
        QARuntime.isUnitTesting
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard !isRunningTests else { return true }
        FirebaseConfig.configureIfNeeded()
        guard !QARuntime.suppressesExternalServices else { return true }
        NotificationService.shared.configurePreferredAppId("org.example.REFLEXAdmin")
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        FirebaseConfig.auth.addStateDidChangeListener { [weak self] _, user in
            guard let self, !self.isRunningTests, user != nil else { return }
            Task {
                await NotificationService.shared.registerCachedDeviceTokenIfAuthenticated()
            }
        }
        if let remoteNotification = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            Task { @MainActor in
                AdminNotificationRouter.handle(userInfo: remoteNotification)
            }
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        guard !QARuntime.suppressesExternalServices, FirebaseConfig.isConfigured else { return }
        FirebaseConfig.setAuthAPNSToken(deviceToken)
        Task {
            await NotificationService.shared.handleAPNsDeviceToken(deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard !QARuntime.suppressesExternalServices, FirebaseConfig.isConfigured else {
            completionHandler(.noData)
            return
        }
        if FirebaseConfig.auth.canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }

        completionHandler(.noData)
    }

    func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        guard !isRunningTests, FirebaseConfig.isConfigured else { return false }
        if !QARuntime.suppressesExternalServices, FirebaseConfig.auth.canHandle(url) {
            return true
        }

        if url.scheme == "reflex-admin", url.host == "orders" {
            let orderId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            Task { @MainActor in
                if let appState = AdminNotificationRouter.appState {
                    appState.routeToOrderNotification(orderId: orderId.isEmpty ? nil : orderId)
                } else {
                    let routeValue = orderId.isEmpty ? "orders" : orderId
                    UserDefaults.standard.set(routeValue, forKey: AdminNotificationRouting.pendingOrderIdKey)
                }
            }
            return true
        }

        return false
    }
}

extension AdminAppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .badge, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        guard AdminNotificationPayload.isNewOrderAlert(userInfo) else { return }

        await MainActor.run {
            AdminNotificationRouter.handle(userInfo: userInfo)
        }
    }
}

extension AdminAppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard !QARuntime.suppressesExternalServices else { return }
        guard !isRunningTests, let fcmToken, !fcmToken.isEmpty else { return }
        Task {
            await NotificationService.shared.registerDeviceToken(fcmToken)
            await NotificationService.shared.registerCachedDeviceTokenIfAuthenticated()
            await MainActor.run {
                NotificationCenter.default.post(name: .adminDeviceTokenDidRegister, object: nil)
            }
        }
    }
}
