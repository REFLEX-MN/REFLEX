import Foundation
import UserNotifications
import FirebaseFirestore
import FirebaseMessaging
#if canImport(UIKit)
import UIKit
#endif

private enum NotificationServiceError: LocalizedError {
    case invalidMessagingToken

    var errorDescription: String? {
        switch self {
        case .invalidMessagingToken:
            return "FCM token хоосон байна"
        }
    }
}

@Observable
public class NotificationService: NSObject {
    public static let shared = NotificationService()

    private struct DeviceInstallationRequest: Encodable, Sendable {
        let token: String
        let platform: String
        let appId: String
    }

    private struct DeviceInstallationResponse: Decodable, Sendable {
        let id: String
        let tokenHash: String
        let isActive: Bool
    }

    private struct DeviceInstallationDeactivateResponse: Decodable, Sendable {
        let deactivated: Bool
    }

    private struct AdminDeviceInstallationRequest: Encodable, Sendable {
        let token: String
        let platform: String
    }

    private static let adminIOSAppId = "org.example.REFLEXAdmin"

    private struct NotificationPreferencesResponse: Decodable, Sendable {
        let userId: String
        let orderUpdates: Bool
        let promotions: Bool
        let newArrivals: Bool

        func toPreferences() -> NotificationPreferences {
            NotificationPreferences(
                orderUpdates: orderUpdates,
                promotions: promotions,
                newArrivals: newArrivals
            )
        }
    }

    private struct NotificationPreferencesUpdateRequest: Encodable, Sendable {
        let orderUpdates: Bool
        let promotions: Bool
        let newArrivals: Bool
    }

    // MARK: - Published State

    public var isAuthorized = false
    public var deviceToken: String?
    public var preferences = NotificationPreferences()
    public var unreadCount = 0
    public var unreadAdminNewOrderCount = 0
    public var inAppNotifications: [InAppNotificationRecord] = []
    public var isLoading = false
    public var error: Error?
    public private(set) var lastRegistrationDiagnosticSummary = ""

    // MARK: - Private Properties

    private var ordersListener: ListenerRegistration?
    private let notificationCenter = UNUserNotificationCenter.current()
    private let unreadOrderUpdatesKey = "has_unread_order_updates"
    private let installationIdKey = "notification_installation_id"
    private let persistedFCMTokenKey = "reflex_persisted_fcm_token"
    private let orderStatusCacheKey = "notification_order_status_cache"
    private let apiClient: APIClientProtocol
    private let userDefaults: UserDefaults
    private var preferredAppId: String?

    private var effectiveAppId: String {
        preferredAppId ?? (Bundle.main.bundleIdentifier ?? "mn.reflex.ios")
    }

    private override init() {
        apiClient = APIClient.shared
        userDefaults = .standard
        super.init()
        checkAuthorizationStatus()
    }

    public func configurePreferredAppId(_ appId: String) {
        let trimmed = appId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        preferredAppId = trimmed
    }

    deinit {
        ordersListener?.remove()
    }

    // MARK: - Permission Management

    public func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        guard !QARuntime.suppressesExternalServices else { return .denied }
        return await notificationSettings().authorizationStatus
    }

    /// Shows the system notification permission dialog when the user has not been asked yet.
    @discardableResult
    public func promptForPermissionIfNotDetermined() async -> Bool {
        let status = await notificationAuthorizationStatus()
        guard status == .notDetermined else {
            return authorizationStatusAllowsNotifications(status)
        }
        return await requestPermission()
    }

    @discardableResult
    public func requestPermission() async -> Bool {
        guard !QARuntime.suppressesExternalServices else { return false }
        do {
            let granted = try await notificationCenter.requestAuthorization(
                options: [.alert, .badge, .sound]
            )
            await MainActor.run {
                self.isAuthorized = granted
            }

            if granted {
#if canImport(UIKit)
                await MainActor.run {
                    UIApplication.shared.registerForRemoteNotifications()
                }
#endif
            }

            return granted
        } catch {
            return false
        }
    }

    public func prepareRemoteNotificationRegistration() async {
        guard !QARuntime.suppressesExternalServices else { return }
#if canImport(UIKit)
        await MainActor.run {
            UIApplication.shared.registerForRemoteNotifications()
        }
#endif
    }

    @discardableResult
    public func syncAuthorizationStatus() async -> Bool {
        guard !QARuntime.suppressesExternalServices else { return false }
        let settings = await notificationSettings()
        let isGranted = authorizationStatusAllowsNotifications(settings.authorizationStatus)

        await MainActor.run {
            self.isAuthorized = isGranted
        }

        return isGranted
    }

    public func checkAuthorizationStatus() {
        guard !QARuntime.suppressesExternalServices else { return }
        notificationCenter.getNotificationSettings { settings in
            Task { @MainActor in
                self.isAuthorized = self.authorizationStatusAllowsNotifications(settings.authorizationStatus)
            }
        }
    }

    private func notificationSettings() async -> UNNotificationSettings {
        await withCheckedContinuation { continuation in
            notificationCenter.getNotificationSettings { settings in
                continuation.resume(returning: settings)
            }
        }
    }

    private func authorizationStatusAllowsNotifications(
        _ status: UNAuthorizationStatus
    ) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied, .notDetermined:
            return false
        @unknown default:
            return false
        }
    }

    // MARK: - Device Token Management

    public func handleAPNsDeviceToken(_ tokenData: Data) async {
        guard !QARuntime.suppressesExternalServices else { return }
        FirebaseConfig.messaging.setAPNSToken(tokenData, type: FirebaseConfig.messagingAPNSTokenType)
        await syncMessagingToken()
    }

    public func syncMessagingToken() async {
        guard !QARuntime.suppressesExternalServices else { return }
        do {
            let token = try await fetchMessagingToken()
            await cacheDeviceToken(token)
            await registerDeviceToken(token)
        } catch {
            let detail = error.localizedDescription.lowercased()
            if detail.contains("apns") || detail.contains("apn") {
                await recordRegistrationDiagnostic(success: false, detail: "apns_token_pending")
            } else {
                await recordRegistrationDiagnostic(success: false, detail: "fcm_error:\(error.localizedDescription)")
            }
            await MainActor.run {
                self.error = error
            }
        }
        await registerCachedDeviceTokenIfAuthenticated()
    }

    public func waitForCachedDeviceToken(timeout: TimeInterval = 12) async -> String? {
        guard !QARuntime.suppressesExternalServices else { return nil }
        if let token = await MainActor.run(body: { deviceToken }), !token.isEmpty {
            return token
        }

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var finished = false
            let finish: (String?) -> Void = { value in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                continuation.resume(returning: value)
            }

            let observer = NotificationCenter.default.addObserver(
                forName: .deviceTokenDidCache,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else {
                    finish(nil)
                    return
                }
                Task {
                    let token = await MainActor.run { self.deviceToken }
                    finish(token)
                }
            }

            Task {
                let deadline = Date().addingTimeInterval(timeout)
                while Date() < deadline {
                    if let token = await MainActor.run(body: { self.deviceToken }), !token.isEmpty {
                        NotificationCenter.default.removeObserver(observer)
                        finish(token)
                        return
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                NotificationCenter.default.removeObserver(observer)
                finish(nil)
            }
        }
    }

    public func persistedFCMTokenForRegistration() -> String? {
        let inMemory = deviceToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !inMemory.isEmpty {
            return inMemory
        }
        let stored = userDefaults.string(forKey: persistedFCMTokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? nil : stored
    }

    private func cacheDeviceToken(_ tokenString: String) async {
        let trimmedToken = tokenString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else { return }
        await MainActor.run {
            self.deviceToken = trimmedToken
            self.userDefaults.set(trimmedToken, forKey: self.persistedFCMTokenKey)
            NotificationCenter.default.post(name: .deviceTokenDidCache, object: nil)
        }
    }

    public func registerCachedDeviceTokenIfAuthenticated() async {
        guard !QARuntime.suppressesExternalServices else { return }
        let token = await MainActor.run { deviceToken }
        guard let token, !token.isEmpty else { return }
        await registerDeviceToken(token)
    }

    public func registerDeviceToken(_ tokenString: String) async {
        guard !QARuntime.suppressesExternalServices else { return }
        let trimmedToken = tokenString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else { return }

        await cacheDeviceToken(trimmedToken)

        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else {
            await recordRegistrationDiagnostic(success: false, detail: "firebase_auth_missing")
            return
        }

        do {
            let response: DeviceInstallationResponse = try await apiClient.request(
                "/v1/notifications/installations",
                method: .post,
                body: DeviceInstallationRequest(
                    token: trimmedToken,
                    platform: "ios",
                    appId: effectiveAppId
                ),
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            userDefaults.set(response.id, forKey: installationIdKey)
            await recordRegistrationDiagnostic(
                success: true,
                detail: "registered:\(effectiveAppId):\(response.id.prefix(8))"
            )
            await MainActor.run {
                NotificationCenter.default.post(
                    name: .deviceInstallationDidRegister,
                    object: nil,
                    userInfo: ["appId": effectiveAppId]
                )
            }
            await registerAdminDeviceInstallationIfAllowed()
        } catch {
            let detail: String
            if case let BackendAPIError.server(statusCode, response) = error {
                detail = "http_\(statusCode):\(response.code)"
            } else if case BackendAPIError.unauthenticated = error {
                detail = "unauthenticated"
            } else {
                detail = error.localizedDescription
            }
            await recordRegistrationDiagnostic(success: false, detail: detail)
            await MainActor.run {
                self.error = error
            }
        }
    }

    /// Mirrors the FCM token to the Admin app id when the signed-in user has staff/admin API access.
    public func registerAdminDeviceInstallationIfAllowed() async {
        guard !QARuntime.suppressesExternalServices else { return }
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else { return }
        guard let token = persistedFCMTokenForRegistration() else { return }

        do {
            let response: AdminDeviceInstallationResponse = try await apiClient.request(
                "/v1/admin/device-installation",
                method: .post,
                body: AdminDeviceInstallationRequest(token: token, platform: "ios"),
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: UUID().uuidString,
                queryItems: nil,
                headers: nil
            )
            await recordRegistrationDiagnostic(
                success: true,
                detail: "registered:\(Self.adminIOSAppId):\(response.id.prefix(8))"
            )
        } catch {
            if case let BackendAPIError.server(statusCode, _) = error, statusCode == 403 {
                return
            }
        }
    }

    private func recordRegistrationDiagnostic(success: Bool, detail: String) async {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let summary = success ? "OK \(detail) @\(stamp)" : "FAIL \(detail) @\(stamp)"
        await MainActor.run {
            self.lastRegistrationDiagnosticSummary = summary
        }
    }

    @discardableResult
    public func deactivateDeviceToken() async -> Bool {
        guard !QARuntime.suppressesExternalServices else { return true }
        guard let installationId = userDefaults.string(forKey: installationIdKey),
              !installationId.isEmpty else { return true }
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else { return false }

        do {
            let response: DeviceInstallationDeactivateResponse = try await apiClient.request(
                "/v1/notifications/installations/\(installationId)",
                method: .delete,
                body: Optional<String>.none,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            if response.deactivated {
                userDefaults.removeObject(forKey: installationIdKey)
                return true
            }
            return false
        } catch {
            await MainActor.run {
                self.error = error
            }
            return false
        }
    }

    private func fetchMessagingToken() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            FirebaseConfig.messaging.token { token, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let token, !token.isEmpty else {
                    continuation.resume(throwing: NotificationServiceError.invalidMessagingToken)
                    return
                }

                continuation.resume(returning: token)
            }
        }
    }

    private func deactivateStaleIOSTokens(for userId: String, keeping activeToken: String) async throws {
        return
    }

    // MARK: - In-app notification feed

    public func refreshInAppNotifications() async {
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else {
            await MainActor.run {
                self.inAppNotifications = []
                self.unreadAdminNewOrderCount = 0
            }
            return
        }

        do {
            let records: [InAppNotificationRecord] = try await apiClient.request(
                "/v1/notifications",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            let adminAlerts = records.filter(\.isAdminNewOrder)
            await MainActor.run {
                self.inAppNotifications = records
                self.unreadAdminNewOrderCount = adminAlerts.filter { !$0.isRead }.count
                self.unreadCount = records.filter { !$0.isRead }.count
            }
        } catch {
            await MainActor.run {
                self.error = error
            }
        }
    }

    public func markInAppNotificationRead(notificationId: String) async {
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else { return }

        do {
            let _: InAppNotificationRecord = try await apiClient.request(
                "/v1/notifications/\(notificationId)/read",
                method: .post,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )
            await refreshInAppNotifications()
        } catch {
            await MainActor.run {
                self.error = error
            }
        }
    }

    // MARK: - Preferences Management

    public func loadPreferences(userId: String) async {
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else { return }
        _ = userId

        await MainActor.run { self.isLoading = true }
        defer { Task { @MainActor in self.isLoading = false } }

        do {
            let response: NotificationPreferencesResponse = try await apiClient.request(
                "/v1/notifications/preferences",
                method: .get,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )

            await MainActor.run {
                self.preferences = response.toPreferences()
                self.error = nil
            }
        } catch {
            await applyDefaultPreferences(error: error)
        }
    }

    private func applyDefaultPreferences(error: Error? = nil) async {
        await MainActor.run {
            self.preferences = NotificationPreferences()
            self.error = error
        }
    }

    public func updatePreferences(_ newPreferences: NotificationPreferences, userId: String) async throws {
        guard FirebaseConfig.isConfigured, FirebaseConfig.auth.currentUser != nil else { return }
        _ = userId

        let previousPreferences = await MainActor.run { () -> NotificationPreferences in
            let previous = self.preferences
            self.preferences = newPreferences
            self.isLoading = true
            return previous
        }

        defer { Task { @MainActor in self.isLoading = false } }

        do {
            let response: NotificationPreferencesResponse = try await apiClient.request(
                "/v1/notifications/preferences",
                method: .patch,
                body: NotificationPreferencesUpdateRequest(
                    orderUpdates: newPreferences.orderUpdates,
                    promotions: newPreferences.promotions,
                    newArrivals: newPreferences.newArrivals
                ),
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )

            await MainActor.run {
                self.preferences = response.toPreferences()
                self.error = nil
            }
        } catch {
            await MainActor.run {
                self.preferences = previousPreferences
                self.error = error
            }
            throw error
        }
    }

    // MARK: - Realtime Order Subscriptions

    public func subscribeToOrderUpdates(userId: String) {
        guard FirebaseConfig.isConfigured else { return }

        // Remove existing listener
        unsubscribeFromOrderUpdates()
        clearPendingOrderStatusNotifications()

        ordersListener = FirebaseConfig.ordersCollection
            .whereField("userId", isEqualTo: userId)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self = self else { return }
                guard error == nil else { return }

                snapshot?.documentChanges.forEach { change in
                    switch change.type {
                    case .added:
                        self.cacheOrderStatus(from: change.document)
                    case .modified:
                        Task {
                            await self.handleOrderUpdate(change.document)
                        }
                    case .removed:
                        self.removeCachedOrderStatus(orderId: change.document.documentID)
                    }
                }
            }
    }

    public func unsubscribeFromOrderUpdates() {
        ordersListener?.remove()
        ordersListener = nil
        userDefaults.removeObject(forKey: orderStatusCacheKey)
        clearPendingOrderStatusNotifications()
    }

    private func handleOrderUpdate(_ document: DocumentSnapshot) async {
        guard let data = document.data(),
              let statusString = data["status"] as? String,
              let newStatus = OrderStatus(rawValue: statusString) else {
            return
        }
        let orderId = document.documentID
        guard shouldHandleOrderStatusUpdate(orderId: orderId, newStatus: newStatus) else { return }

        // Use the Firestore listener only to keep in-app state current.
        // Remote push is already sent by the backend for order status changes.
        guard preferences.orderUpdates else { return }

        markUnreadOrderUpdates(orderId: document.documentID)
    }

    private func markUnreadOrderUpdates(orderId: String) {
        UserDefaults.standard.set(true, forKey: unreadOrderUpdatesKey)
        Task { @MainActor in
            NotificationCenter.default.post(
                name: .didReceiveOrderUpdate,
                object: nil,
                userInfo: ["orderId": orderId]
            )
        }
    }

    private func cachedOrderStatuses() -> [String: String] {
        userDefaults.dictionary(forKey: orderStatusCacheKey) as? [String: String] ?? [:]
    }

    private func cacheOrderStatus(from document: DocumentSnapshot) {
        guard let data = document.data(),
              let statusString = data["status"] as? String,
              OrderStatus(rawValue: statusString) != nil else {
            return
        }
        updateCachedOrderStatus(orderId: document.documentID, status: statusString)
    }

    private func shouldHandleOrderStatusUpdate(orderId: String, newStatus: OrderStatus) -> Bool {
        let cachedStatuses = cachedOrderStatuses()
        let previousStatus = cachedStatuses[orderId]
        updateCachedOrderStatus(orderId: orderId, status: newStatus.rawValue)
        return previousStatus != nil && previousStatus != newStatus.rawValue
    }

    private func updateCachedOrderStatus(orderId: String, status: String) {
        var cachedStatuses = cachedOrderStatuses()
        cachedStatuses[orderId] = status
        userDefaults.set(cachedStatuses, forKey: orderStatusCacheKey)
    }

    private func removeCachedOrderStatus(orderId: String) {
        var cachedStatuses = cachedOrderStatuses()
        cachedStatuses.removeValue(forKey: orderId)
        userDefaults.set(cachedStatuses, forKey: orderStatusCacheKey)
    }

    public func clearPendingOrderStatusNotifications() {
        notificationCenter.getPendingNotificationRequests { requests in
            let identifiers = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("order-") }
            guard !identifiers.isEmpty else { return }
            self.notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
    }

    // MARK: - Local Notifications

    public func scheduleOrderStatusNotification(orderId: String, newStatus: OrderStatus) async {
        guard newStatus.shouldNotify else { return }

        let shortId = String(orderId.prefix(8)).uppercased()

        let content = UNMutableNotificationContent()
        content.title = newStatus.notificationTitle
        content.body = newStatus.notificationBody(orderId: shortId)
        content.sound = .default
        content.badge = NSNumber(value: unreadCount + 1)
        content.userInfo = [
            "type": NotificationType.orderUpdate.rawValue,
            "order_id": orderId
        ]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "order-\(orderId)-\(newStatus.rawValue)",
            content: content,
            trigger: trigger
        )

        do {
            try await notificationCenter.add(request)
            await MainActor.run {
                self.unreadCount += 1
            }
        } catch {
            // Failed to schedule notification
        }
    }

    public func schedulePromotionNotification(title: String, body: String, productId: UUID? = nil) async {
        guard preferences.promotions else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        var userInfo: [String: Any] = ["type": NotificationType.promotion.rawValue]
        if let productId = productId {
            userInfo["product_id"] = productId.uuidString
        }
        content.userInfo = userInfo

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "promotion-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            // Failed to schedule promotion notification
        }
    }

    public func scheduleNewArrivalNotification(productName: String, productId: UUID) async {
        guard preferences.newArrivals else { return }

        let content = UNMutableNotificationContent()
        content.title = "Шинэ бүтээгдэхүүн"
        content.body = "\(productName) нэмэгдлээ!"
        content.sound = .default
        content.userInfo = [
            "type": NotificationType.newArrival.rawValue,
            "product_id": productId.uuidString
        ]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "new-arrival-\(productId.uuidString)",
            content: content,
            trigger: trigger
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            // Failed to schedule new arrival notification
        }
    }

    // MARK: - Notification Tap Handlers

    public func handleOrderNotificationTap(orderId: String) {
        NotificationCenter.default.post(
            name: .didTapOrderNotification,
            object: nil,
            userInfo: ["orderId": orderId]
        )
    }

    public func handlePromotionNotificationTap() {
        NotificationCenter.default.post(
            name: .didTapPromotionNotification,
            object: nil
        )
    }

    public func handleNewArrivalNotificationTap(productId: String) {
        let uuid = UUID(uuidString: productId) ?? productId.deterministicUUID
        NotificationCenter.default.post(
            name: .didTapNewArrivalNotification,
            object: nil,
            userInfo: ["productId": uuid]
        )
    }

    // MARK: - Badge Management

    public func clearBadge() {
        Task { @MainActor in
            self.unreadCount = 0
            try? await UNUserNotificationCenter.current().setBadgeCount(0)
        }
    }

    public func updateBadgeCount(_ count: Int) {
        Task { @MainActor in
            self.unreadCount = count
            try? await UNUserNotificationCenter.current().setBadgeCount(count)
        }
    }
}

// MARK: - Notification Names

public extension Notification.Name {
    static let didTapOrderNotification = Notification.Name("didTapOrderNotification")
    static let didTapPromotionNotification = Notification.Name("didTapPromotionNotification")
    static let didTapNewArrivalNotification = Notification.Name("didTapNewArrivalNotification")
    static let didReceiveOrderUpdate = Notification.Name("didReceiveOrderUpdate")
}
