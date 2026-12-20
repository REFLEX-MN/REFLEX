import Foundation
import REFLEXCore

/// DEBUG-only visual verification hooks, driven by launch environment
/// variables (e.g. `SIMCTL_CHILD_REFLEX_FAKE_PREORDER=1 simctl launch ...`).
/// Release builds compile both to constants, so production behavior is
/// identical without the env vars.
enum DebugFlags {
    /// REFLEX_FAKE_LIVE_URL=<url> forces the home LIVE row to that URL.
    static var fakeLiveURL: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_LIVE_URL"]
        #else
        nil
        #endif
    }

    /// REFLEX_START_TAB=shop|cart|profile opens the app on that tab,
    /// so screenshot runs can reach tab roots without UI automation.
    static var startTabName: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_START_TAB"]
        #else
        nil
        #endif
    }

    /// REFLEX_FAKE_CAMPAIGN=1 forces a demo home campaign cover, so
    /// screenshot runs can capture the cover without touching prod config.
    static var fakeCampaign: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_CAMPAIGN"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_CART=1 seeds two catalog items into an empty cart, so
    /// screenshot runs can capture the filled-cart state.
    static var fakeCart: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_CART"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_PREORDER=1 treats every product as preorder(14, 21).
    static var fakePreorder: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_PREORDER"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_ALERTS=1 seeds two stock-alert rows (one armed, one
    /// arrived) on Профайл, so screenshot runs can capture the section
    /// without a signed-in account.
    static var fakeAlerts: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_ALERTS"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_OPEN_CHECKOUT=1 opens the checkout sheet from Сагс on launch
    /// (pair with REFLEX_FAKE_CART=1 to have items in it).
    static var openCheckout: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_OPEN_CHECKOUT"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_USER=1 seeds a signed-in demo user ("Ирмүүн"), so the
    /// authenticated Профайл header is screenshotable without an OTP login.
    static var fakeUser: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_USER"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_FAVORITES=1 seeds four catalog products (sale first) as
    /// favorites in memory, so the Хадгалсан grid and card hearts are
    /// screenshotable. (`simctl spawn defaults write` can't seed them: it
    /// writes the sim-global domain, not the app container.)
    static var fakeFavorites: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_FAVORITES"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_SEARCH_HISTORY=1 seeds the mock's four history chips when
    /// the history is empty, so idle Хайх is screenshotable.
    static var fakeSearchHistory: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_SEARCH_HISTORY"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_OPEN_FAVORITES=1 pushes Хадгалсан from Профайл on launch, so
    /// the favorites grid is screenshotable without UI taps (pair with
    /// REFLEX_FAKE_FAVORITES=1 for content).
    static var openFavorites: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_OPEN_FAVORITES"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_OPEN_PRODUCT=<catalog id> pushes that product from Дэлгүүр on
    /// launch (pair with REFLEX_START_TAB=shop).
    static var openProductId: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_OPEN_PRODUCT"]
        #else
        nil
        #endif
    }

    /// REFLEX_SKIP_PUSH_PROMPT=1 skips the system notification permission
    /// alert on launch, so screenshot runs are not covered by it.
    static var skipPushPrompt: Bool { openFlag("REFLEX_SKIP_PUSH_PROMPT") }

    /// REFLEX_FAKE_TAKEOVER=1 forces the demo event takeover on Нүүр.
    static var fakeTakeover: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_TAKEOVER"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_OPEN_SETTINGS / _ADDRESS / _ORDERS / _AUTH = 1 open the matching
    /// Профайл destination on launch, so utility screens are screenshotable.
    static var openSettings: Bool { openFlag("REFLEX_OPEN_SETTINGS") }
    static var openAddress: Bool { openFlag("REFLEX_OPEN_ADDRESS") }
    static var openOrders: Bool { openFlag("REFLEX_OPEN_ORDERS") }
    static var openAuth: Bool { openFlag("REFLEX_OPEN_AUTH") }
    /// Opens the preorder confirm sheet on product detail (pair with
    /// REFLEX_FAKE_PREORDER=1 and a reflex://product/… deep link).
    static var openPreorderSheet: Bool { openFlag("REFLEX_OPEN_PREORDER") }
    /// Taps Шууд авах on product detail once it appears (pair with a
    /// reflex://product/… deep link), so the buy-now checkout is screenshotable.
    static var openBuyNow: Bool { openFlag("REFLEX_OPEN_BUY_NOW") }

    private static func openFlag(_ name: String) -> Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment[name] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_OPEN_ORDER=1 pushes the demo order from Профайл on launch
    /// (pair with REFLEX_FAKE_ORDER=1), so the Захиалга screen is
    /// screenshotable without a signed-in account.
    static var openOrder: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_OPEN_ORDER"] == "1"
        #else
        false
        #endif
    }

    /// REFLEX_FAKE_ORDER=1 seeds a demo order (with a demo timeline), so
    /// the Захиалгууд row shows the mock's inline "· #24081 хүргэлтэнд".
    static var fakeOrder: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["REFLEX_FAKE_ORDER"] == "1"
        #else
        false
        #endif
    }
}

#if DEBUG
extension AppState {
    /// Screenshot-only favorites: two sale + two regular catalog products,
    /// seeded in memory (never persisted through saveState).
    @MainActor
    func seedDebugFavoritesIfRequested() async {
        guard DebugFlags.fakeFavorites, favoriteProductIds.isEmpty else { return }
        await ProductService.shared.fetchProducts()
        let products = ProductService.shared.products
        let picks = products.filter(\.hasDiscount).prefix(2)
            + products.filter { !$0.hasDiscount }.prefix(2)
        favoriteProductIds = Set(picks.map(\.id))
    }
}

extension Order {
    /// Screenshot-only demo order mirroring the mock's Захиалга screen.
    static var reflexDemo: Order {
        Order(
            id: "24081",
            phone: "+97699112233",
            address: "ХУД, 11-р хороо, Гурван гол хотхон, 42-12",
            items: [
                OrderItem(
                    productId: UUID(),
                    productName: "Урт платье",
                    productImageURL: "https://images.example.invalid/DebugFlags-7454.jpg",
                    size: "M",
                    quantity: 1,
                    price: 95000
                )
            ],
            total: 101_000,
            status: .shipped,
            paymentMethod: "qpay",
            paymentStatus: .paid
        )
    }
}

extension OrderTimeline {
    /// Demo timeline: created→shipped done, delivered pending.
    static func reflexDemo(orderId: String) -> OrderTimeline {
        func hoursAgo(_ hours: Double) -> Date { Date().addingTimeInterval(-3600 * hours) }
        return OrderTimeline(orderId: orderId, status: "shipped", steps: [
            OrderTimelineStep(type: .created, at: hoursAgo(30), done: true),
            OrderTimelineStep(type: .paid, at: hoursAgo(29.9), done: true),
            OrderTimelineStep(type: .confirmed, at: hoursAgo(26), done: true),
            OrderTimelineStep(type: .shipped, at: hoursAgo(5), done: true),
            OrderTimelineStep(type: .delivered, at: nil, done: false),
        ])
    }
}
#endif

extension Product {
    /// Preorder window the UI renders. Same as `preorder` in production;
    /// the DEBUG env hook above can force one for screenshots.
    var displayPreorder: ProductPreorder? {
        preorder ?? (DebugFlags.fakePreorder ? ProductPreorder(etaMinDays: 14, etaMaxDays: 21) : nil)
    }
}
