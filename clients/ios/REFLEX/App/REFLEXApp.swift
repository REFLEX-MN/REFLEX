import SwiftUI
import REFLEXCore

@main
struct REFLEXApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            if !QARuntime.isUnitTesting {
            RootView()
                .environment(appState)
                .preferredColorScheme(appState.appearance.preferredColorScheme)
                .task {
                    // Start the public Home request immediately — it suspends
                    // on the network almost at once, so it doesn't fight the
                    // first frame for main-thread time.
                    ProductService.shared.prewarmHome()

                    // Publish cached Home before synchronous Firebase setup so
                    // SDK startup never holds back the first usable frame. The
                    // network fetch keeps running in parallel either way.
                    await ProductService.shared.awaitCacheHydration()
                    appDelegate.finishLaunchSetup()

                    #if DEBUG
                    Task { await appState.seedDebugFavoritesIfRequested() }
                    #endif

                    setupNotifications()
                    AnalyticsService.trackAppOpen()
                    AnalyticsService.trackScreen("Home")

                    // Check for existing session and restore if valid
                    await AuthService.shared.checkSession()
                    if AuthService.shared.isAuthenticated, let user = AuthService.shared.currentUser {
                        appState.onUserLogin(user: user)
                    }

                    // Fetch Remote Config before checking version requirements.
                    _ = await RemoteConfigService.shared.fetchAndActivate()
                    RemoteConfigService.shared.checkAppVersion()
                    appState.updateRequired = RemoteConfigService.shared.updateRequired
                }
                .onChange(of: appState.isAuthenticated) { _, isAuthenticated in
                    handleAuthenticationChange(isAuthenticated)
                }
                // SwiftUI lifecycle delivers custom-scheme and universal
                // links here, never to the UIApplicationDelegate URL methods.
                .onOpenURL { url in
                    appDelegate.handleIncomingURL(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { userActivity in
                    if let url = userActivity.webpageURL {
                        appDelegate.handleIncomingURL(url)
                    }
                }
            }
        }
    }

    private func setupNotifications() {
        guard !QARuntime.suppressesExternalServices, !DebugFlags.skipPushPrompt else { return }
        NotificationService.shared.clearPendingOrderStatusNotifications()
        Task {
            // Ask only after Home is visible and Firebase setup is complete.
            _ = await NotificationService.shared.promptForPermissionIfNotDetermined()
            let isAuthorized = await NotificationService.shared.syncAuthorizationStatus()
            if isAuthorized {
                await MainActor.run {
                    UIApplication.shared.registerForRemoteNotifications()
                }
                if AuthService.shared.isAuthenticated {
                    await NotificationService.shared.syncMessagingToken()
                }
            }
        }
    }

    private func handleAuthenticationChange(_ isAuthenticated: Bool) {
        if isAuthenticated, let userId = appState.currentUser?.id {
            Task {
                async let loadPreferences: Void = NotificationService.shared.loadPreferences(userId: userId)
                NotificationService.shared.subscribeToOrderUpdates(userId: userId)
                if appState.currentUser?.hasAdminAppAccess == true {
                    _ = await NotificationService.shared.promptForPermissionIfNotDetermined()
                }
                let isAuthorized = await NotificationService.shared.syncAuthorizationStatus()
                if isAuthorized {
                    async let syncToken: Void = NotificationService.shared.syncMessagingToken()
                    _ = await (loadPreferences, syncToken)
                } else {
                    _ = await loadPreferences
                }
            }
        } else {
            NotificationService.shared.unsubscribeFromOrderUpdates()
        }
    }
}


// MARK: - Sort Option
enum SortOption: String, CaseIterable {
    case newest = "Шинэ"
    case priceAsc = "Үнэ ↑"
    case priceDesc = "Үнэ ↓"
    case discount = "Хямдрал"
}

@Observable
@MainActor
class AppState {
    private let favoritesKey = "favoriteProductIds"
    private let addressesKey = "savedAddresses"
    private static let cartKey = "savedCartItems"
    private let cartPersistence = CartPersistence(
        fileURL: URL.applicationSupportDirectory.appendingPathComponent("REFLEX/savedCartItems.json"),
        legacyData: UserDefaults.standard.data(forKey: AppState.cartKey)
    )
    private let lastCheckoutKey = "lastCheckoutInfo"
    private let checkoutPhoneVerificationKey = "checkoutPhoneVerificationInfo"
    private let unreadOrderUpdatesKey = "has_unread_order_updates"
    private let checkoutPhoneTrustWindow: TimeInterval = 15 * 60

    /// Favorites and addresses remain debounced; cart writes finish synchronously.
    private var saveTask: Task<Void, Never>?

    // Starts true so the first frame is the black wordmark splash (launch D);
    // SplashView fades it out in well under a second.
    var isShowingSplash = true
    var updateRequired = false
    var selectedTab: Tab = {
        switch DebugFlags.startTabName {
        case "shop": .shop
        case "search": .search
        case "cart": .cart
        case "profile": .profile
        default: .home
        }
    }()
    var isAuthenticated = false
    var currentUser: User?
    var navigateToCategoryId: String? = nil
    var shopNavigationRequestId = UUID()
    var homeNavigationRequestId = UUID()
    // Pre-seeded by REFLEX_OPEN_PRODUCT=<id> so Дэлгүүр pushes that product on
    // appear (simctl openurl shows an "Open in REFLEX?" alert that can't be tapped).
    var navigateToProductId: String? = DebugFlags.openProductId
    /// Home section id to open as a collection screen (reflex://collection/<id>).
    var navigateToCollectionId: String? = nil
    var navigateToOrders = false
    var hideTabBar = false
    var hasUnreadOrderUpdates = false

    /// Гадаад төрх: dark is the default; the switch lives in Профайл.
    var appearance: AppAppearance = AppAppearance.loadStored() {
        didSet { appearance.store() }
    }

    // A live notification must leave any detail screen open on the Home stack.
    func navigateToHome() {
        homeNavigationRequestId = UUID()
        hideTabBar = false
        selectedTab = .home
    }

    func navigateToShop(categoryId: String?) {
        navigateToCategoryId = categoryId ?? Category.allId
        shopNavigationRequestId = UUID()
        selectedTab = .shop
    }

    // Last checkout address (phone comes from account)
    var lastCheckoutDistrict: String?
    var lastCheckoutDistrictId: Int?
    var lastCheckoutKhoroo: String?
    var lastCheckoutHorooId: Int?
    var lastCheckoutBuilding: String?
    var lastCheckoutApartment: String?
    var lastVerifiedCheckoutPhone: String?
    var lastVerifiedCheckoutUserId: String?
    var lastVerifiedCheckoutAt: Date?

    // MARK: - Toast
    var currentToast: Toast?

    func showToast(_ message: String, type: ToastType, duration: TimeInterval = 3.0) {
        currentToast = Toast(message: message, type: type, duration: duration)
    }

    func dismissToast() {
        currentToast = nil
    }

    init() {
        loadState()

        #if DEBUG
        // Screenshot-only signed-in state; no services touched.
        if DebugFlags.fakeUser {
            currentUser = User(
                id: "debug-demo-user",
                phone: "+97699112233",
                email: nil,
                fullName: "Ирмүүн",
                role: .customer,
                createdAt: Date()
            )
            isAuthenticated = true
        }
        #endif
    }

    // MARK: - Cart
    var cartItems: [CartItem] = []

    var cartItemCount: Int {
        cartItems.reduce(0) { $0 + $1.quantity }
    }

    /// One cart line (quantity 1) for the chosen variant, or nil when that
    /// size is out of stock. Сагслах appends it; Шууд авах checks it out alone.
    func makeCartItem(product: Product, size: ProductSize, color: String? = nil) -> CartItem? {
        guard let stockCount = product.stock[size.rawValue], stockCount > 0 else { return nil }
        let variant = ProductVariant(
            id: UUID(),
            size: size,
            color: color,
            stockCount: stockCount,
            sku: "\(product.id)-\(size.rawValue)\(color.map { "-\($0)" } ?? "")"
        )
        return CartItem(
            id: UUID(),
            product: product,
            variant: variant,
            quantity: 1
        )
    }

    func addToCart(product: Product, size: ProductSize, color: String? = nil) {
        guard let item = makeCartItem(product: product, size: size, color: color) else { return }
        cartItems.append(item)
        saveState()
    }

    func removeFromCart(itemId: UUID) {
        cartItems.removeAll { $0.id == itemId }
        saveState()
    }

    func updateQuantity(itemId: UUID, quantity: Int) {
        if let index = cartItems.firstIndex(where: { $0.id == itemId }) {
            if quantity <= 0 {
                cartItems.remove(at: index)
            } else {
                cartItems[index].quantity = quantity
            }
        }
        saveState()
    }

    func clearCart() {
        cartItems.removeAll()
        saveState()
    }

    func reconcileCart(orderId: String, customerId: String, after checkout: CheckoutCartUpdate) throws {
        cartItems = try cartPersistence.reconcile(
            orderId: orderId, customerId: customerId, items: cartItems, after: checkout
        )
        UserDefaults.standard.removeObject(forKey: Self.cartKey)
    }

    // MARK: - Favorites
    var favoriteProductIds: Set<UUID> = []

    func toggleFavorite(productId: UUID) {
        if favoriteProductIds.contains(productId) {
            favoriteProductIds.remove(productId)
        } else {
            favoriteProductIds.insert(productId)
        }
        saveState()
    }

    func isFavorite(productId: UUID) -> Bool {
        favoriteProductIds.contains(productId)
    }

    // MARK: - Orders (for history)
    var orders: [Order] = []

    // MARK: - Addresses
    var addresses: [Address] = []

    func addAddress(_ address: Address) {
        addresses.append(address)
        saveState()

        // Sync to Firebase if authenticated
        guard let userId = currentUser?.id else { return }
        Task {
            try? await ProfileService.shared.saveAddress(address, userId: userId)
        }
    }

    func removeAddress(id: String) {
        addresses.removeAll { $0.id == id }
        saveState()

        // Sync to Firebase if authenticated
        guard let userId = currentUser?.id else { return }
        Task {
            try? await ProfileService.shared.deleteAddress(id: id, userId: userId)
        }
    }

    func updateAddress(_ address: Address) {
        if let index = addresses.firstIndex(where: { $0.id == address.id }) {
            addresses[index] = address
        }
        saveState()

        // Sync to Firebase if authenticated
        guard let userId = currentUser?.id else { return }
        Task {
            try? await ProfileService.shared.saveAddress(address, userId: userId)
        }
    }

    /// Save address from checkout flow (simplified - just phone and address line)
    func saveCheckoutAddress(phone: String, addressLine: String) {
        guard let userId = currentUser?.id else { return }

        let address = Address(
            id: UUID().uuidString,
            userId: userId,
            fullName: currentUser?.fullName ?? "Хэрэглэгч",
            phone: "+976\(phone)",
            city: "Улаанбаатар",
            district: "",
            building: addressLine,
            addressLine: addressLine,
            isDefault: addresses.isEmpty // Make default if first address
        )

        addAddress(address)
    }

    /// Save last checkout address for returning users (phone comes from account)
    func saveLastCheckoutInfo(
        district: String,
        districtId: Int?,
        khoroo: String,
        horooId: Int?,
        building: String,
        apartment: String
    ) {
        lastCheckoutDistrict = district
        lastCheckoutDistrictId = districtId
        lastCheckoutKhoroo = khoroo
        lastCheckoutHorooId = horooId
        lastCheckoutBuilding = building
        lastCheckoutApartment = apartment

        var info: [String: String] = [
            "district": district,
            "khoroo": khoroo,
            "building": building,
            "apartment": apartment
        ]
        if let districtId {
            info["districtId"] = String(districtId)
        }
        if let horooId {
            info["horooId"] = String(horooId)
        }
        if let encoded = try? JSONEncoder().encode(info) {
            UserDefaults.standard.set(encoded, forKey: lastCheckoutKey)
        }
    }

    func saveCheckoutPhoneVerification(phone: String, userId: String, verifiedAt: Date = Date()) {
        let normalizedPhone = String(phone.filter { $0.isNumber }.prefix(8))
        guard normalizedPhone.count == 8, !userId.isEmpty else { return }

        lastVerifiedCheckoutPhone = normalizedPhone
        lastVerifiedCheckoutUserId = userId
        lastVerifiedCheckoutAt = verifiedAt

        let info = CheckoutPhoneVerificationInfo(
            phone: normalizedPhone,
            userId: userId,
            verifiedAt: verifiedAt
        )
        if let encoded = try? JSONEncoder().encode(info) {
            UserDefaults.standard.set(encoded, forKey: checkoutPhoneVerificationKey)
        }
    }

    func isCheckoutPhoneTrusted(phone: String, userId: String, now: Date = Date()) -> Bool {
        guard !userId.isEmpty else { return false }
        guard
            let storedPhone = lastVerifiedCheckoutPhone,
            let storedUserId = lastVerifiedCheckoutUserId,
            let storedVerifiedAt = lastVerifiedCheckoutAt
        else {
            return false
        }

        let normalizedPhone = String(phone.filter { $0.isNumber }.prefix(8))
        guard normalizedPhone.count == 8 else { return false }

        guard storedUserId == userId, storedPhone == normalizedPhone else { return false }
        return now.timeIntervalSince(storedVerifiedAt) <= checkoutPhoneTrustWindow
    }

    // MARK: - Profile Sync

    func syncProfileFromFirebase() {
        guard let userId = currentUser?.id else { return }

        Task {
            await ProfileService.shared.fetchProfile(userId: userId)

            await MainActor.run {
                // Sync addresses from Firebase
                if !ProfileService.shared.addresses.isEmpty {
                    self.addresses = ProfileService.shared.addresses
                    self.saveState()
                }

                // Update user info if available
                if let profile = ProfileService.shared.profile {
                    self.currentUser = User(
                        id: userId,
                        phone: profile.phone ?? self.currentUser?.phone,
                        email: profile.email ?? self.currentUser?.email,
                        fullName: profile.fullName ?? self.currentUser?.fullName,
                        role: self.currentUser?.role ?? .customer,
                        createdAt: self.currentUser?.createdAt ?? Date()
                    )
                }
            }
        }
    }

    func onUserLogin(user: User) {
        currentUser = user
        isAuthenticated = true
        syncProfileFromFirebase()

        // Sync orders after login
        Task {
            guard let fetchedOrders = try? await OrderService.shared.fetchOrders(),
                  !Task.isCancelled else { return }
            await MainActor.run {
                guard currentUser?.id == user.id,
                      FirebaseConfig.currentUserId == user.id else { return }
                orders = fetchedOrders
            }
        }

        // Setup notifications for authenticated user
        Task {
            async let loadPreferences: Void = NotificationService.shared.loadPreferences(userId: user.id)
            async let syncToken: Void = NotificationService.shared.syncMessagingToken()
            NotificationService.shared.subscribeToOrderUpdates(userId: user.id)
            _ = await (loadPreferences, syncToken)
        }
    }

    func onUserLogout() {
        currentUser = nil
        isAuthenticated = false
        Task { @MainActor in StockAlertService.shared.reset() }
        favoriteProductIds.removeAll()
        addresses.removeAll()
        cartItems.removeAll()
        orders.removeAll()
        lastCheckoutDistrict = nil
        lastCheckoutDistrictId = nil
        lastCheckoutKhoroo = nil
        lastCheckoutHorooId = nil
        lastCheckoutBuilding = nil
        lastCheckoutApartment = nil
        lastVerifiedCheckoutPhone = nil
        lastVerifiedCheckoutUserId = nil
        lastVerifiedCheckoutAt = nil
        hasUnreadOrderUpdates = false
        NotificationService.shared.unsubscribeFromOrderUpdates()
        saveTask?.cancel()
        UserDefaults.standard.removeObject(forKey: favoritesKey)
        UserDefaults.standard.removeObject(forKey: addressesKey)
        try? cartPersistence.clear()
        UserDefaults.standard.removeObject(forKey: Self.cartKey)
        UserDefaults.standard.removeObject(forKey: lastCheckoutKey)
        UserDefaults.standard.removeObject(forKey: checkoutPhoneVerificationKey)
        UserDefaults.standard.removeObject(forKey: unreadOrderUpdatesKey)
    }

    func onAccountDeleted() {
        currentUser = nil
        isAuthenticated = false
        Task { @MainActor in StockAlertService.shared.reset() }
        favoriteProductIds.removeAll()
        addresses.removeAll()
        cartItems.removeAll()
        orders.removeAll()
        lastCheckoutDistrict = nil
        lastCheckoutDistrictId = nil
        lastCheckoutKhoroo = nil
        lastCheckoutHorooId = nil
        lastCheckoutBuilding = nil
        lastCheckoutApartment = nil
        lastVerifiedCheckoutPhone = nil
        lastVerifiedCheckoutUserId = nil
        lastVerifiedCheckoutAt = nil
        hasUnreadOrderUpdates = false
        NotificationService.shared.unsubscribeFromOrderUpdates()
        saveTask?.cancel()
        UserDefaults.standard.removeObject(forKey: favoritesKey)
        UserDefaults.standard.removeObject(forKey: addressesKey)
        try? cartPersistence.clear()
        UserDefaults.standard.removeObject(forKey: Self.cartKey)
        UserDefaults.standard.removeObject(forKey: lastCheckoutKey)
        UserDefaults.standard.removeObject(forKey: checkoutPhoneVerificationKey)
        UserDefaults.standard.removeObject(forKey: unreadOrderUpdatesKey)
    }

    // MARK: - Notifications

    var notificationBadgeCount: Int {
        NotificationService.shared.unreadCount
    }

    var pendingOrderNavigation: String?
    var pendingProductNavigation: UUID?

    func markUnreadOrderUpdates() {
        hasUnreadOrderUpdates = true
        UserDefaults.standard.set(true, forKey: unreadOrderUpdatesKey)
    }

    func clearUnreadOrderUpdates() {
        hasUnreadOrderUpdates = false
        UserDefaults.standard.set(false, forKey: unreadOrderUpdatesKey)
    }

    func syncUnreadOrderUpdatesFromStorage() {
        hasUnreadOrderUpdates = UserDefaults.standard.bool(forKey: unreadOrderUpdatesKey)
    }

    func handleNotificationDeepLink(_ deepLink: String) {
        guard let url = URL(string: deepLink),
              let route = CustomerDeepLink(url: url) else { return }

        switch route {
        case .home:
            navigateToHome()
        case .orders(let orderId):
            pendingOrderNavigation = orderId
            selectedTab = .profile
            navigateToOrders = true
        case .product(let productId):
            navigateToProductId = productId
            selectedTab = .shop
        case .category(let categoryId):
            navigateToShop(categoryId: categoryId)
        case .collection(let sectionId):
            navigateToCollectionId = sectionId
            selectedTab = .home
        }
    }

    // MARK: - Persistence

    /// Cart writes cannot queue an old snapshot behind checkout reconciliation.
    /// Favorites and addresses still batch rapid changes for 300ms.
    private func saveState() {
        if (try? cartPersistence.saveItems(cartItems)) != nil {
            UserDefaults.standard.removeObject(forKey: Self.cartKey)
        }
        saveTask?.cancel()

        // Capture current state before async
        let favorites = favoriteProductIds
        let addrs = addresses

        saveTask = Task { @MainActor in
            // Debounce: wait 300ms for rapid changes to settle
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }

            // The actor keeps these writes ordered with logout/account deletion.
            let favoriteStrings = favorites.map { $0.uuidString }
            UserDefaults.standard.set(favoriteStrings, forKey: self.favoritesKey)

            if let addressData = try? JSONEncoder().encode(addrs) {
                UserDefaults.standard.set(addressData, forKey: self.addressesKey)
            }
        }
    }

    private func loadState() {
        // One-time migration: clear stale random-UUID favorites from before the deterministic UUID fix
        let migrationKey = "favoritesUUIDMigrationV1"
        if !UserDefaults.standard.bool(forKey: migrationKey) {
            UserDefaults.standard.removeObject(forKey: favoritesKey)
            UserDefaults.standard.set(true, forKey: migrationKey)
        }

        // Load favorites
        if let favoriteStrings = UserDefaults.standard.stringArray(forKey: favoritesKey) {
            favoriteProductIds = Set(favoriteStrings.compactMap { UUID(uuidString: $0) })
        }

        // Load addresses
        if let data = UserDefaults.standard.data(forKey: addressesKey),
           let decoded = try? JSONDecoder().decode([Address].self, from: data) {
            addresses = decoded
        }

        // Load cart
        if let savedItems = try? cartPersistence.loadItems() {
            cartItems = savedItems
        }

        // Load last checkout address (phone comes from account)
        if let data = UserDefaults.standard.data(forKey: lastCheckoutKey),
           let info = try? JSONDecoder().decode([String: String].self, from: data) {
            lastCheckoutDistrict = info["district"]
            lastCheckoutDistrictId = info["districtId"].flatMap(Int.init)
            lastCheckoutKhoroo = info["khoroo"]
            lastCheckoutHorooId = info["horooId"].flatMap(Int.init)
            lastCheckoutBuilding = info["building"]
            lastCheckoutApartment = info["apartment"]
        }

        if let data = UserDefaults.standard.data(forKey: checkoutPhoneVerificationKey),
           let info = try? JSONDecoder().decode(CheckoutPhoneVerificationInfo.self, from: data) {
            lastVerifiedCheckoutPhone = info.phone
            lastVerifiedCheckoutUserId = info.userId
            lastVerifiedCheckoutAt = info.verifiedAt
        }

        hasUnreadOrderUpdates = UserDefaults.standard.bool(forKey: unreadOrderUpdatesKey)
    }

}

private struct CheckoutPhoneVerificationInfo: Codable {
    let phone: String
    let userId: String
    let verifiedAt: Date
}

enum Tab: String, CaseIterable {
    case home = "Нүүр"
    case shop = "Дэлгүүр"
    case search = "Хайх"
    case cart = "Сагс"
    case profile = "Профайл"

    var icon: String {
        switch self {
        case .home: return "house"
        case .shop: return "square.grid.2x2"
        case .search: return "magnifyingglass"
        case .cart: return "bag"
        case .profile: return "person"
        }
    }

    var iconFilled: String {
        switch self {
        case .home: return "house.fill"
        case .shop: return "square.grid.2x2.fill"
        case .search: return "magnifyingglass"
        case .cart: return "bag.fill"
        case .profile: return "person.fill"
        }
    }
}
