import SwiftUI
import REFLEXCore
import Observation

@MainActor
@Observable
final class AdminAppState {
    static let appReviewSandboxPhone = "+97699000001"

    private let authProvider: AdminAuthProviding
    private let profileProvider: AdminProfileProviding
    private let pinStore: AdminPINStoreProviding

    private var didBootstrap = false

    var isAppReviewDemoEnabled = false
    var isAuthenticated = false
    var currentUser: User?
    var isLoading = false
    var error: String?

    var isPINSetup = false
    var isPINVerified = false
    var failedPINAttempts = 0
    var isLocked = false

    var toast: Toast?
    // Orders are the daily job, so the app always lands there.
    var selectedTab: AdminTab = .orders
    // Гадаад төрх: persisted; .system follows the device.
    var appearance: AdminAppearance = AdminAppearance.loadStored() {
        didSet { appearance.store() }
    }
    var pendingOrderNavigation: String?
    /// Bumped when an order changes outside the Orders list (e.g. the detail
    /// sheet opened from a push); the list reloads when it changes.
    private(set) var ordersRevision = 0
    var adminPushRegistrationLabel = "Шалгаагүй"
    var adminPushRegistrationDiagnostic = ""

    init(
        authProvider: AdminAuthProviding? = nil,
        profileProvider: AdminProfileProviding? = nil,
        pinStore: AdminPINStoreProviding? = nil
    ) {
        self.authProvider = authProvider ?? FirebaseAdminAuthProvider()
        self.profileProvider = profileProvider ?? BackendAdminProfileProvider()
        self.pinStore = pinStore ?? KeychainHelper.shared
    }

    func bootstrap() async {
        #if DEBUG
        // Screenshot hook: fake a full-admin session so deep admin screens
        // can be captured on the sim without login. Push registration stays
        // inert because Firebase auth has no signed-in user.
        if ProcessInfo.processInfo.environment["REFLEX_ADMIN_FAKE_SESSION"] == "1" {
            didBootstrap = true
            isAuthenticated = true
            isPINSetup = true
            isPINVerified = true
            currentUser = User(
                id: "debug-admin",
                phone: "+97600000000",
                email: nil,
                fullName: "Debug Admin",
                role: .admin,
                createdAt: Date()
            )
            selectedTab = .home
            return
        }
        #endif
        if ProcessInfo.processInfo.arguments.contains("-AppReviewDemo") {
            enableAppReviewDemo()
            if let selectedTab = appReviewDemoSelectedTab() {
                self.selectedTab = selectedTab
            }
            return
        }
        guard !isAppReviewDemoEnabled else { return }
        guard !didBootstrap else { return }
        didBootstrap = true
        await refreshSession()
    }

    func refreshSession() async {
        guard !isAppReviewDemoEnabled else { return }
        guard let user = authProvider.currentUser else {
            resetSessionState(clearError: true)
            return
        }

        await verifyAdminAccess(userId: user.uid)
    }

    func verifyAdminAccess(userId: String) async {
        isLoading = true
        defer { isLoading = false }

        do {
            guard let authenticatedUser = authProvider.currentUser, authenticatedUser.uid == userId else {
                applyAccessFailure(message: "Нэвтрэлт хүчингүй байна", shouldSignOut: false)
                return
            }

            // The App Review sandbox phone gets an isolated demo session and
            // must never touch the production backend or allowlist.
            if authenticatedUser.phoneNumber == Self.appReviewSandboxPhone {
                enableAppReviewSandbox(userId: userId, phone: authenticatedUser.phoneNumber)
                return
            }

            var tokenRoleValue = try await authenticatedUser.roleClaim(forceRefresh: true)
            if adminRole(from: tokenRoleValue) == nil {
                do {
                    if try await profileProvider.bootstrapAllowlistedAdmin() {
                        tokenRoleValue = try await authenticatedUser.roleClaim(forceRefresh: true)
                    }
                } catch {
                    if !isAllowlistedBootstrapDenial(error) {
                        throw error
                    }
                }
            }

            guard let tokenRole = adminRole(from: tokenRoleValue) else {
                applyAccessFailure(
                    message: "Энэ дугаарт админ эрх өгөөгүй байна.",
                    shouldSignOut: true
                )
                return
            }

            await NotificationService.shared.prepareRemoteNotificationRegistration()
            await NotificationService.shared.syncMessagingToken()
            _ = await NotificationService.shared.waitForCachedDeviceToken(timeout: 8)

            let profile: BackendAdminSessionResponse.Profile
            do {
                profile = try await profileProvider.fetchAdminProfile()
            } catch {
                if isRecoverableMissingProfileError(error) {
                    currentUser = User(
                        id: userId,
                        phone: authenticatedUser.phoneNumber,
                        email: authenticatedUser.email,
                        fullName: authenticatedUser.displayName,
                        role: tokenRole,
                        createdAt: Date()
                    )
                    isAuthenticated = true
                    self.error = nil
                    failedPINAttempts = 0
                    isLocked = false
                    refreshPINState(forUserId: userId)
                    showToast("Админ профайл автоматаар сэргээгдэх хүртэл түр нэвтрүүллээ.", type: .info)
                    Task { await syncAdminNotifications() }
                    return
                }
                throw error
            }
            guard let profileRole = adminRole(from: profile.role), profileRole == tokenRole else {
                applyAccessFailure(
                    message: "Админ эрхийн мэдээлэл зөрүүтэй байна. Дахин нэвтэрнэ үү.",
                    shouldSignOut: true
                )
                return
            }

            currentUser = User(
                id: userId,
                phone: profile.phone ?? authenticatedUser.phoneNumber,
                email: profile.email ?? authenticatedUser.email,
                fullName: profile.fullName ?? authenticatedUser.displayName,
                role: tokenRole,
                createdAt: profile.createdAt,
                canRecordSales: profile.canRecordSales
            )
            isAuthenticated = true
            error = nil
            failedPINAttempts = 0
            isLocked = false
            refreshPINState(forUserId: userId)
            Task { await syncAdminNotifications() }
        } catch {
            applyAccessFailure(
                message: error.localizedDescription,
                shouldSignOut: authProvider.currentUser?.uid == userId
            )
        }
    }

    func signOut() {
        if isAppReviewDemoEnabled {
            disableAppReviewDemo()
            return
        }
        try? authProvider.signOut()
        resetSessionState(clearError: true)
    }

    func enableAppReviewDemo() {
        enableAppReviewSandbox(userId: "app-review-sandbox", phone: Self.appReviewSandboxPhone)
    }

    func disableAppReviewDemo() {
        resetSessionState(clearError: true)
        isAppReviewDemoEnabled = false
    }

    private func appReviewDemoSelectedTab() -> AdminTab? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-AppReviewDemoTab"), arguments.indices.contains(index + 1) else {
            return nil
        }

        switch arguments[index + 1].lowercased() {
        case "dashboard":
            return .dashboard
        case "orders":
            return .orders
        case "products":
            return .products
        case "users":
            return .users
        case "operations":
            return .operations
        default:
            return nil
        }
    }

    private func enableAppReviewSandbox(userId: String, phone: String?) {
        resetSessionState(clearError: true)
        isAppReviewDemoEnabled = true
        isAuthenticated = true
        currentUser = User(
            id: userId,
            phone: phone ?? Self.appReviewSandboxPhone,
            email: "app-review@reflex.example",
            fullName: "Apple Review Sandbox",
            role: .admin,
            createdAt: Date()
        )
        isPINSetup = true
        isPINVerified = true
        selectedTab = .dashboard
        showToast("App Review sandbox enabled", type: .info)
    }

    func checkPINSetup() {
        guard let userId = currentUser?.id ?? authProvider.currentUser?.uid else {
            isPINSetup = false
            isPINVerified = false
            return
        }
        refreshPINState(forUserId: userId)
    }

    @discardableResult
    func setupPIN(_ pin: String) -> Bool {
        guard let userId = currentUser?.id,
              isValidPIN(pin),
              let pinHash = pin.securePINHash() else { return false }
        pinStore.savePINHash(pinHash, forUserId: userId)
        isPINSetup = true
        isPINVerified = true
        failedPINAttempts = 0
        isLocked = false
        Task { await syncAdminNotifications() }
        return true
    }

    @discardableResult
    func verifyPIN(_ pin: String) -> Bool {
        guard !isLocked, let userId = currentUser?.id, isValidPIN(pin) else { return false }
        guard let storedHash = pinStore.getPINHash(forUserId: userId) else { return false }

        if pin.matchesPINHash(storedHash) {
            if !storedHash.hasPrefix("v2$"), let upgradedHash = pin.securePINHash() {
                pinStore.savePINHash(upgradedHash, forUserId: userId)
            }
            failedPINAttempts = 0
            isPINVerified = true
            isLocked = false
            Task { await syncAdminNotifications() }
            return true
        }

        failedPINAttempts += 1
        if failedPINAttempts >= 5 {
            isLocked = true
            signOut()
        }
        return false
    }

    func resetPIN() {
        guard let userId = currentUser?.id else { return }
        pinStore.deletePINHash(forUserId: userId)
        isPINSetup = false
        isPINVerified = false
    }

    @discardableResult
    func resetPINAfterReauthentication(userId: String) -> Bool {
        guard let currentUserId = currentUser?.id, currentUserId == userId else {
            showToast("Дахин баталгаажуулсан хэрэглэгч таарахгүй байна.", type: .error)
            return false
        }

        pinStore.deletePINHash(forUserId: currentUserId)
        isPINSetup = false
        isPINVerified = false
        failedPINAttempts = 0
        isLocked = false
        showToast("PIN кодоо шинээр тохируулна уу.", type: .info)
        return true
    }

    func showToast(_ message: String, type: ToastType = .info, duration: TimeInterval = 3.0) {
        toast = Toast(message: message, type: type, duration: duration)
    }

    func dismissToast() {
        toast = nil
    }

    func ordersDidChange() {
        ordersRevision += 1
    }

    func routeToOrderNotification(orderId: String?) {
        let routeValue = (orderId?.isEmpty == false) ? orderId! : "orders"
        pendingOrderNavigation = orderId
        selectedTab = .orders
        UserDefaults.standard.set(routeValue, forKey: AdminNotificationRouting.pendingOrderIdKey)
    }

    func consumePendingOrderNotification() {
        guard let pendingOrderId = UserDefaults.standard.string(forKey: AdminNotificationRouting.pendingOrderIdKey),
              !pendingOrderId.isEmpty else {
            return
        }
        UserDefaults.standard.removeObject(forKey: AdminNotificationRouting.pendingOrderIdKey)
        if pendingOrderId != "orders" {
            pendingOrderNavigation = nil
            pendingOrderNavigation = pendingOrderId
        }
        selectedTab = .orders
    }

    private func isValidPIN(_ pin: String) -> Bool {
        (4...6).contains(pin.count) && pin.allSatisfy(\.isNumber)
    }

    private func adminRole(from rawValue: String?) -> UserRole? {
        guard let rawValue, let role = UserRole(rawValue: rawValue), role == .admin || role == .staff else {
            return nil
        }
        return role
    }

    private func isRecoverableMissingProfileError(_ error: any Error) -> Bool {
        if case let BackendAPIError.server(statusCode, response) = error,
           statusCode == 404 {
            return response.code == "not_found"
                || response.error.localizedCaseInsensitiveContains("profile not found")
        }

        let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.localizedCaseInsensitiveContains("profile not found")
            || message.localizedCaseInsensitiveContains("not found")
    }

    private func isAllowlistedBootstrapDenial(_ error: any Error) -> Bool {
        if case let BackendAPIError.server(statusCode, _) = error {
            return statusCode == 403
        }
        return false
    }

    private func refreshPINState(forUserId userId: String) {
        if pinStore.legacyPINHash() != nil {
            pinStore.deleteLegacyPINHash()
            pinStore.deletePINHash(forUserId: userId)
        }

        isPINSetup = pinStore.getPINHash(forUserId: userId) != nil
        isPINVerified = false
    }

    func refreshPushRegistration() {
        Task {
            await syncAdminNotifications()
        }
    }

    func handleDeviceTokenRegistered() {
        Task {
            await verifyAdminPushRegistration()
        }
    }

    func sendTestOrderPushAlert() {
        guard isAuthenticated, isPINVerified else {
            showToast("Эхлээд PIN баталгаажуулна уу.", type: .info)
            return
        }
        Task {
            guard await ensureFirebaseAuthReadyForAPI() else {
                adminPushRegistrationLabel = "Нэвтрэлт"
                showToast("Нэвтрэлт дуусаагүй байна. Дахин нэвтэрнэ үү.", type: .error)
                return
            }
            await syncAdminNotifications()
            do {
                let result = try await profileProvider.sendTestOrderPush()
                adminPushRegistrationLabel = result.delivered ? "Идэвхтэй" : "Бүртгэгдээгүй"
                if result.delivered {
                    let destination = result.adminInstallationCount > 0
                        ? "REFLEX Admin"
                        : "REFLEX (хэрэглэгчийн апп)"
                    showToast("Тест мэдэгдэл илгээгдлээ (\(destination)). Мэдэгдлийг товшино уу.", type: .info)
                } else if result.reason == "no_push_ready_installation"
                    || result.reason == "no_admin_installation"
                    || result.adminInstallationCount == 0 {
                    showToast(
                        "Мэдэгдэл бүртгэгдээгүй. REFLEX Admin эсвэл REFLEX апп дээр мэдэгдэл зөвшөөрөөд Шинэчлэх дарна уу.",
                        type: .error
                    )
                } else {
                    showToast("Тест мэдэгдэл хүргэгдсэнгүй (\(result.reason ?? "тодорхойгүй")).", type: .error)
                }
            } catch {
                adminPushRegistrationLabel = pushRegistrationErrorLabel(error)
                showToast("Тест мэдэгдэл: \(error.localizedDescription)", type: .error)
            }
        }
    }

    private func ensureFirebaseAuthReadyForAPI() async -> Bool {
        authProvider.currentUser != nil
    }

    private func syncAdminNotifications() async {
        guard !isAppReviewDemoEnabled else { return }
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard await ensureFirebaseAuthReadyForAPI() else {
            adminPushRegistrationLabel = "Нэвтрэлт"
            return
        }

        await NotificationService.shared.prepareRemoteNotificationRegistration()

        let isAuthorized = await NotificationService.shared.syncAuthorizationStatus()
        if !isAuthorized {
            _ = await NotificationService.shared.requestPermission()
        }

        await NotificationService.shared.syncMessagingToken()
        let cachedToken = await NotificationService.shared.waitForCachedDeviceToken(timeout: 12)
        await NotificationService.shared.registerCachedDeviceTokenIfAuthenticated()

        var adminRouteRegistered = false
        if let cachedToken, !cachedToken.isEmpty {
            do {
                let registration = try await profileProvider.registerAdminDeviceInstallation(token: cachedToken)
                adminRouteRegistered = registration.isActive
                adminPushRegistrationDiagnostic = "OK admin_route:\(registration.adminAppId):\(registration.id.prefix(8))"
            } catch {
                let routeDetail: String
                if case let BackendAPIError.server(statusCode, response) = error {
                    routeDetail = "admin_route_http_\(statusCode):\(response.code)"
                } else {
                    routeDetail = "admin_route:\(error.localizedDescription)"
                }
                adminPushRegistrationDiagnostic = "FAIL \(routeDetail)"
            }
        } else {
            adminPushRegistrationDiagnostic = NotificationService.shared.lastRegistrationDiagnosticSummary
        }

        if !adminRouteRegistered {
            if adminPushRegistrationDiagnostic.isEmpty {
                adminPushRegistrationDiagnostic = NotificationService.shared.lastRegistrationDiagnosticSummary
            }
            if let error = NotificationService.shared.error {
                adminPushRegistrationLabel = pushRegistrationErrorLabel(error)
                if isPINVerified {
                    showToast("Мэдэгдэл бүртгэхэд алдаа: \(error.localizedDescription)", type: .error)
                }
                return
            }
            if cachedToken == nil {
                adminPushRegistrationLabel = "Токен байхгүй"
                if isPINVerified {
                    showToast("Мэдэгдлийн токен олдсонгүй. REFLEX апп дээр мэдэгдэл ирж болно.", type: .info)
                }
                return
            }
        }

        if !isAuthorized, isPINVerified {
            showToast("Утасны тохиргоонд мэдэгдэл хаалттай байна. Бүртгэлийг үргэлжлүүлж байна.", type: .info)
        }
        adminPushRegistrationDiagnostic = NotificationService.shared.lastRegistrationDiagnosticSummary
        await verifyAdminPushRegistration()
    }

    private func verifyAdminPushRegistration() async {
        guard isAuthenticated else { return }
        guard await ensureFirebaseAuthReadyForAPI() else {
            adminPushRegistrationLabel = "Нэвтрэлт"
            return
        }
        do {
            let status = try await profileProvider.fetchPushRegistrationStatus()
            let pushReadyCount = status.pushReadyInstallationCount
                ?? max(status.adminInstallationCount, status.customerInstallationCount ?? 0)
            if pushReadyCount > 0 {
                adminPushRegistrationLabel = status.adminInstallationCount > 0
                    ? "Идэвхтэй"
                    : "Идэвхтэй (REFLEX)"
                if isPINVerified {
                    showToast(
                        status.adminInstallationCount > 0
                            ? "Шинэ захиалгын мэдэгдэл идэвхтэй"
                            : "Мэдэгдэл REFLEX апп дээр ирнэ. REFLEX Admin-ийг нээнэ үү.",
                        type: .info
                    )
                }
            } else {
                let bundleId = Bundle.main.bundleIdentifier ?? "unknown"
                adminPushRegistrationLabel = "Бүртгэгдээгүй"
                if isPINVerified {
                    showToast(
                        "Мэдэгдэл серверт бүртгэгдээгүй (\(bundleId)). REFLEX Admin-ийг дахин нээнэ үү.",
                        type: .error
                    )
                }
            }
        } catch {
            adminPushRegistrationLabel = pushRegistrationErrorLabel(error)
            if isPINVerified {
                showToast("Мэдэгдэл төлөв: \(error.localizedDescription)", type: .error)
            }
        }
    }

    private func pushRegistrationErrorLabel(_ error: Error) -> String {
        if case let BackendAPIError.server(statusCode, _) = error {
            return "Алдаа \(statusCode)"
        }
        if case BackendAPIError.unauthenticated = error {
            return "Нэвтрэлт"
        }
        return "Алдаа"
    }

    private func applyAccessFailure(message: String, shouldSignOut: Bool) {
        if shouldSignOut {
            try? authProvider.signOut()
            showToast(message, type: .error)
        }

        didBootstrap = false
        error = message
        isAuthenticated = false
        currentUser = nil
        isPINSetup = false
        isPINVerified = false
        failedPINAttempts = 0
        isLocked = false
        selectedTab = .dashboard
    }

    private func resetSessionState(clearError: Bool) {
        didBootstrap = false
        isAppReviewDemoEnabled = false
        isAuthenticated = false
        currentUser = nil
        isPINSetup = false
        isPINVerified = false
        failedPINAttempts = 0
        isLocked = false
        selectedTab = .dashboard
        if clearError {
            error = nil
        }
    }
}

enum AdminTab: String, CaseIterable {
    case dashboard = "Хяналт"
    case orders = "Захиалга"
    case sales = "Борлуулалт"
    case products = "Бараа"
    case home = "Нүүр"
    case operations = "Цэс"
    case categories = "Ангилал"
    case campaigns = "Кампайн"
    case notifications = "Мэдэгдэл"
    case users = "Хэрэглэгч"

    var icon: String {
        switch self {
        case .dashboard: return "chart.bar.fill"
        case .orders: return "bag.fill"
        case .sales: return "banknote.fill"
        case .products: return "tshirt.fill"
        case .home: return "house.fill"
        case .operations: return "line.3.horizontal"
        case .categories: return "square.grid.2x2.fill"
        case .campaigns: return "megaphone.fill"
        case .notifications: return "bell.fill"
        case .users: return "person.2.fill"
        }
    }
}
