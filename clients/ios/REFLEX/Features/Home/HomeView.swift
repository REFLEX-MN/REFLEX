import SwiftUI
import REFLEXCore

/// A1 "Marketplace classic" home: sticky search and category tabs, promo
/// strip, round category icons, coupon cards, flash sale, then the endless
/// "Танд зориулсан" feed. State cards (live, takeover, active order,
/// restock) and the campaign cover still show when the backend sends them.
struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var stockAlerts = StockAlertService.shared
    @State private var couponService = CouponService.shared

    @State private var homeCampaign: HomeCampaign?
    @State private var homeTakeover: HomeTakeover?
    @State private var homeLive: HomeLive?
    @State private var personalRail: [Product] = []
    @State private var openCollectionId: String?

    @State private var selectedTabId = Category.allId
    @State private var feedLimit = Self.feedPageSize
    @State private var quickAddProduct: Product?
    /// Bumped when the soonest flash sale ends, so the rail drops it.
    @State private var flashClock = Date()

    private static let feedPageSize = 20

    /// Latest undelivered, uncancelled order — surfaces as the compact
    /// active-order card at the top of home. Expired payments are abandoned
    /// checkouts, not live orders, so they never count.
    private var activeOrder: Order? {
        #if DEBUG
        if DebugFlags.fakeOrder {
            return .reflexDemo
        }
        #endif
        return appState.orders
            .filter {
                !$0.isArchived
                    && $0.status != .delivered
                    && $0.status != .cancelled
                    && $0.paymentStatus != .expired
            }
            .max { $0.createdAt < $1.createdAt }
    }

    /// Most recently triggered stock alert (backend fired it on restock),
    /// resolved against the home product pool for the Ирлээ card.
    private var restockedAlert: (product: Product, size: String)? {
        let pool = homeProductPool
        for alert in stockAlerts.triggeredAlerts {
            if let product = pool.first(where: { $0.sourceId == alert.productId }) {
                return (product, alert.size)
            }
        }
        return nil
    }

    /// Takeover the customer may actually see: switched on and, when the
    /// backend scheduled an end, not yet past it. Cached/offline payloads can
    /// carry an expired takeover, so presence alone is not enough.
    private var visibleTakeover: HomeTakeover? {
        #if DEBUG
        // Screenshot hook: the mock's MIDNIGHT DROP takeover.
        if DebugFlags.fakeTakeover {
            return HomeTakeover(
                active: true,
                title: "MIDNIGHT DROP",
                subtitle: "09.15 · 18:00",
                imageURL: "https://images.example.invalid/HomeView-2833.jpg"
            )
        }
        #endif
        guard let takeover = homeTakeover, takeover.active else { return nil }
        if let endsAt = takeover.endsAt, endsAt <= Date() { return nil }
        return takeover
    }

    /// Live row the customer may see. The backend only serves `live` while
    /// the stream switch is on, so presence means showable. The DEBUG env
    /// hook forces a row for screenshots.
    private var visibleLive: HomeLive? {
        if let fakeURL = DebugFlags.fakeLiveURL {
            return HomeLive(url: fakeURL)
        }
        return homeLive
    }

    /// Every product the home already knows: curated rails first (so the
    /// admin's picks lead the feed), then the full catalog once it loads.
    /// Each product shows its newest copy (by `updatedAt`) across the home
    /// rails and the catalog, which refresh on different schedules, so the
    /// feed, flash rail and quick add show current price and stock.
    private var homeProductPool: [Product] {
        let service = ProductService.shared
        let curated = service.featuredProducts
            + service.homeSections.filter(\.isVisible).sorted { $0.sortOrder < $1.sortOrder }.flatMap(\.products)
            + service.newArrivals
            + service.saleProducts
        return (curated + service.products).uniqued(withCatalog: service.products)
    }

    /// Catalog categories for the tabs and round icons, in admin order.
    private var catalogCategories: [Category] {
        let special: Set<String> = [Category.allId, Category.newArrivalsId, Category.saleId]
        return ProductService.shared.categories
            .filter { !special.contains($0.id) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var categoryTabs: [HomeCategoryTab] {
        var tabs = [HomeCategoryTab(id: Category.allId, title: "Бүгд")]
        if !ProductService.shared.newArrivals.isEmpty {
            tabs.append(HomeCategoryTab(id: Category.newArrivalsId, title: "Шинэ"))
        }
        tabs += catalogCategories.map {
            HomeCategoryTab(id: $0.id, title: $0.name.capitalized(with: Locale(identifier: "mn_MN")))
        }
        return tabs
    }

    /// Category image, else the first product photo in that category.
    private func categoryPhoto(_ category: Category) -> String? {
        if let imageURL = category.imageURL, !imageURL.isEmpty { return imageURL }
        let image = homeProductPool.first { $0.categoryId == category.id }?.primaryImage
        return image?.thumbnailURL ?? image?.url
    }

    /// "Танд зориулсан": personal picks, then the pool, filtered by the tab.
    private var feedProducts: [Product] {
        let pool = (personalRail + homeProductPool).uniqued(withCatalog: ProductService.shared.products)
        switch selectedTabId {
        case Category.allId: return pool
        case Category.newArrivalsId: return pool.filter(\.isNewArrival)
        default: return pool.filter { $0.categoryId == selectedTabId }
        }
    }

    /// Products with a sale end still ahead, soonest first.
    private var flashProducts: [Product] {
        homeProductPool
            .compactMap { product in product.flashSaleEnd(now: flashClock).map { (product, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// Promo strip coupon note: the best amount off, else free delivery.
    private var couponNote: String? {
        let offered = couponService.offeredCoupons
        if let best = offered.filter({ $0.type == .amountOff }).max(by: { $0.amount < $1.amount }) {
            return "Купон \(best.headline)"
        }
        return offered.contains { $0.type == .freeDelivery } ? "Үнэгүй хүргэлтийн купон" : nil
    }

    @MainActor
    private func applyServiceSnapshot() {
        homeCampaign = ProductService.shared.homeCampaign
        if homeCampaign == nil, DebugFlags.fakeCampaign {
            homeCampaign = HomeCampaign(
                title: "RETRO RUNNERS",
                kicker: "Намар 2026",
                imageURL: "https://images.example.invalid/HomeView-7062.jpg"
            )
        }
        homeTakeover = ProductService.shared.homeTakeover
        homeLive = ProductService.shared.homeLive
    }

    /// Personal picks that lead the feed: similar products for the latest
    /// order item or a saved product. Empty when there is no seed.
    private func loadPersonalRail() async {
        let pool = homeProductPool
        var seedSourceId: String?

        if let latestOrder = appState.orders
            .filter({ !$0.isArchived })
            .max(by: { $0.createdAt < $1.createdAt }),
           let item = latestOrder.items.first {
            seedSourceId = pool.first { $0.id == item.productId }?.sourceId
        }
        if seedSourceId == nil {
            // Favorites are stored as an unordered set; any saved product
            // is an acceptable personalization seed.
            seedSourceId = pool.first { appState.isFavorite(productId: $0.id) }?.sourceId
        }

        guard let seedSourceId else { return }
        personalRail = Array(await ProductService.shared.fetchSimilarProducts(productId: seedSourceId).prefix(10))
    }

    /// Campaign/takeover deep links: web URLs open externally, everything
    /// else goes through the shared notification deep-link routing.
    private func openDeepLink(_ deepLink: String?) {
        guard let deepLink, !deepLink.isEmpty else { return }
        if let url = URL(string: deepLink), url.scheme == "http" || url.scheme == "https" {
            UIApplication.shared.open(url)
            return
        }
        appState.handleNotificationDeepLink(deepLink)
    }

    /// Opens a collection requested by a cover or push link (reflex://collection/<id>).
    private func consumePendingCollectionNavigation() {
        guard let sectionId = appState.navigateToCollectionId else { return }
        appState.navigateToCollectionId = nil
        openCollectionId = sectionId
    }

    /// One Firestore query; keeps the previous list when the fetch fails.
    private func refreshOrders() async {
        #if DEBUG
        // Screenshot hook: the demo order stands in for the fetch, so the
        // ocard and the Захиалгууд row match the mock without an account.
        if DebugFlags.fakeOrder {
            if appState.orders.isEmpty { appState.orders = [.reflexDemo] }
            return
        }
        #endif
        guard let userId = appState.currentUser?.id,
              let orders = try? await OrderService.shared.fetchOrders(),
              !Task.isCancelled, appState.currentUser?.id == userId,
              FirebaseConfig.currentUserId == userId else { return }
        appState.orders = orders
    }

    private func openOrder(_ order: Order) {
        appState.pendingOrderNavigation = order.id
        appState.navigateToOrders = true
        appState.selectedTab = .profile
    }

    @MainActor
    private func needsHomeFetch() -> Bool {
        ProductService.shared.campaigns.isEmpty
            || ProductService.shared.featuredProducts.isEmpty
            || ProductService.shared.homeSettings == .default
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 14) {
                    if selectedTabId == Category.allId {
                        promoBlocks
                    }

                    HomeBlockTitle(title: "ТАНД ЗОРИУЛСАН")
                        .padding(.top, 4)

                    ForYouFeed(
                        products: feedProducts,
                        limit: feedLimit,
                        onReachEnd: { feedLimit += Self.feedPageSize },
                        onQuickAdd: { quickAddProduct = $0 }
                    )
                }
                .padding(.bottom, Spacing.md)
            }
            .background(Color.backgroundPrimary.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                HomeSearchHeader(tabs: categoryTabs, selectedTabId: $selectedTabId)
                    .compactDynamicTypeLimit()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $openCollectionId) { sectionId in
                CollectionView(sectionId: sectionId)
            }
            .sheet(item: $quickAddProduct) { product in
                QuickAddSheet(product: product)
                    .environment(appState)
                    .presentationDetents([.height(380), .large])
                    .presentationBackground(Color.backgroundPrimary)
                    .presentationCornerRadius(0)
            }
            .onAppear(perform: consumePendingCollectionNavigation)
            .onChange(of: appState.navigateToCollectionId) {
                consumePendingCollectionNavigation()
            }
            .onChange(of: selectedTabId) {
                feedLimit = Self.feedPageSize
            }
            .task {
                // /v1/catalog/home first (fast); the full catalog after it
                // feeds the endless grid.
                applyServiceSnapshot()
                if needsHomeFetch() {
                    await ProductService.shared.fetchHome()
                    applyServiceSnapshot()
                }
                async let coupons: Void = couponService.refresh()
                async let catalog: Void = ProductService.shared.fetchProducts()
                _ = await (coupons, catalog)

                if appState.isAuthenticated {
                    await stockAlerts.hydrate()
                    // Orders otherwise only sync at login, so the active-order
                    // card would go stale mid-session.
                    await refreshOrders()
                }
                await loadPersonalRail()
            }
            // Claim status belongs to the signed-in customer.
            .task(id: appState.currentUser?.id) {
                await couponService.refresh()
            }
            // Re-render the rail when its soonest sale ends.
            .task(id: flashProducts.first?.saleEndsAt) {
                guard let end = flashProducts.first?.saleEndsAt else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 0.5))
                guard !Task.isCancelled else { return }
                flashClock = Date()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                flashClock = Date()
                Task {
                    await couponService.refresh()
                    guard appState.isAuthenticated else { return }
                    await refreshOrders()
                    await stockAlerts.hydrate(force: true)
                }
            }
            // The saved copy shows first and skips the fetch above; launch's
            // prewarm still refreshes the service, so pick that up here.
            .onChange(of: ProductService.shared.lastHomeFetchAt) {
                applyServiceSnapshot()
            }
        }
    }

    /// Everything above the feed on the Бүгд tab, in the mock's order.
    @ViewBuilder
    private var promoBlocks: some View {
        HomePromoStrip(deliveryFee: DeliveryOption.delivery.fee, couponNote: couponNote)

        // Your state when it exists: live stream, event, order, restock.
        if let live = visibleLive {
            HomeLiveRow(live: live)
        }
        if let takeover = visibleTakeover {
            HomeTakeoverCover(takeover: takeover) {
                openDeepLink(takeover.deepLink)
            }
        }
        if let order = activeOrder {
            ActiveOrderCard(order: order) {
                openOrder(order)
            }
        }
        if let restock = restockedAlert {
            RestockCard(product: restock.product, size: restock.size)
        }

        if !catalogCategories.isEmpty {
            HomeCategoryCircles(categories: Array(catalogCategories.prefix(10)), photoFor: categoryPhoto)
        }

        let coupons = couponService.offeredCoupons
        if !coupons.isEmpty {
            CouponCardRow(coupons: coupons)
        }

        let flash = flashProducts
        if let endsAt = flash.first?.saleEndsAt {
            FlashSaleRail(products: flash, endsAt: endsAt)
                .padding(.top, 4)
        }

        if let campaign = homeCampaign {
            HomeCampaignCover(campaign: campaign) {
                openDeepLink(campaign.deepLink)
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Home Tag Badge
/// Small brand-red rectangle with white text ("ШИНЭ", "EVENT", "Ирлээ").
/// Cover badges are uppercased by the mock's .ck text-transform.
/// One of the only sanctioned red surfaces in v2.1.
struct HomeTagBadge: View {
    let text: String

    var body: some View {
        Text(text)
            // Mock .bdg: 9px w700 (11pt), 0.04em tracking.
            .font(.reflexBody(11, weight: .bold))
            .tracking(0.45)
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Rectangle().fill(Color.brandRed))
    }
}

// MARK: - Live Row
/// Slim full-width entry point to the Facebook live stream (home payload's
/// optional "live" field). Red dot is the sanctioned live signal. No in-app
/// player: tapping opens the URL and Facebook takes over.
struct HomeLiveRow: View {
    let live: HomeLive

    private var title: String {
        live.title ?? "Шууд дамжуулалт"
    }

    var body: some View {
        Button {
            if let url = URL(string: live.url) {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack(spacing: Spacing.xs) {
                Circle()
                    .fill(Color.brandRed)
                    .frame(width: 7, height: 7)

                Text("LIVE")
                    .font(.reflexBody(11, weight: .bold))
                    .tracking(1.2)
                    .foregroundColor(.textPrimary)

                Text(title)
                    .font(.reflexBody(13))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)
                    .padding(.leading, 2)

                Spacer(minLength: Spacing.sm)

                Text("Үзэх →")
                    .font(.reflexBody(12, weight: .semibold))
                    .foregroundColor(.textPrimary)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, Spacing.sm)
            .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Шууд дамжуулалт, \(title), үзэх")
    }
}

// MARK: - Active Order Card
/// Compact card shown while an order is undelivered and uncancelled. The red
/// dot is the live order signal; tapping opens the order.
struct ActiveOrderCard: View {
    let order: Order
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Mock .ocard: 12.5px w700 title, 11px gray status, 6.5pt live
            // dot centered on the title line; vertical pad absorbs the
            // mock's 1.5 line-height air.
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Захиалга #\(order.shortDisplayId)")
                        .font(.reflexBody(15.5, weight: .bold))
                        .foregroundColor(.textPrimary)

                    Spacer()

                    Circle()
                        .fill(Color.brandRed)
                        .frame(width: 6.5, height: 6.5)
                }

                Text(order.status.displayName(isPickup: order.isPickup))
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 16)
            .background(Rectangle().strokeBorder(Color.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 17)
        .accessibilityLabel("Захиалга \(order.shortDisplayId), \(order.status.displayName(isPickup: order.isPickup))")
    }
}

// MARK: - Restock Card
/// Compact card for a recently restocked size the user asked to be told
/// about; the red Ирлээ badge marks the restock.
struct RestockCard: View {
    let product: Product
    let size: String

    var body: some View {
        NavigationLink(destination: ProductDetailView(product: product)) {
            HStack(spacing: Spacing.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(product.name) · \(size)")
                        .font(.reflexBody(13, weight: .semibold))
                        .foregroundColor(.textPrimary)
                        .lineLimit(1)

                    Text("Хүссэн хэмжээ ирсэн")
                        .font(.reflexBody(11))
                        .foregroundColor(.textSecondary)
                }

                Spacer()

                HomeTagBadge(text: "Ирлээ")
            }
            .padding(Spacing.sm)
            .background(Rectangle().strokeBorder(Color.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 17)
        .accessibilityLabel("\(product.name), \(size) хэмжээ ирсэн")
    }
}

// MARK: - Cover Scrim
/// Mock .cover .cv: 0.15 black at top fading out by 40%, then deepening to
/// 0.78 at the bottom. Local because the shared reflexFade lacks the top tint.
private let coverScrim = LinearGradient(
    stops: [
        .init(color: .black.opacity(0.15), location: 0),
        .init(color: .black.opacity(0), location: 0.4),
        .init(color: .black.opacity(0.78), location: 1)
    ],
    startPoint: .top,
    endPoint: .bottom
)

/// Mock .cover .cu link: 10.5px caps with 0.18em tracking over a hairline
/// underline hung ~8pt below the ink (border-bottom, not a text underline).
struct CoverLinkLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.reflexBody(13))
            .tracking(2.3)
            .foregroundColor(.white)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(height: 1)
            }
    }
}

// MARK: - Campaign Cover
/// Single campaign cover fed by the home payload's optional "campaign" field.
/// Kicker (with red ШИНЭ badge) only renders when the backend sends one.
struct HomeCampaignCover: View {
    let campaign: HomeCampaign
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear
                .frame(height: 307) // approved deviation: 307pt, not mock 206px
                .overlay(
                    // Optional muted looping cover video; the image is the
                    // poster while loading and the fallback on failure.
                    Group {
                        if let videoURL = campaign.videoURL.flatMap(URL.init(string:)) {
                            LoopingVideoView(url: videoURL, posterURL: campaign.imageURL)
                        } else {
                            CachedImage(urlString: campaign.imageURL, highResolution: true)
                        }
                    }
                )
                .overlay(coverScrim)
                .overlay(alignment: .bottomLeading) {
                    // Mock .cc gaps (ink to ink): kicker→title 21pt,
                    // title→ҮЗЭХ 26pt; the paddings below land those with
                    // SwiftUI's tighter line boxes.
                    VStack(alignment: .leading, spacing: 0) {
                        if let kicker = campaign.kicker {
                            HStack(spacing: Spacing.xs) {
                                HomeTagBadge(text: "ШИНЭ")
                                Text(kicker.uppercased())
                                    .font(.reflexBody(12))
                                    .tracking(2.6)
                                    .foregroundColor(.white.opacity(0.93)) // #EDEDED
                            }
                            .padding(.leading, 3) // mock .ck text-indent 0.22em
                        }

                        Text(campaign.title)
                            .font(.reflexHeavy(32))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 11)

                        CoverLinkLabel(text: "ҮЗЭХ")
                            .padding(.top, 16)
                    }
                    .padding(.horizontal, 17)
                    .padding(.bottom, 15)
                }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(campaign.title), үзэх")
    }
}

// MARK: - Event Takeover Cover
/// Backend-switched full-screen event state; the normal home keeps scrolling
/// beneath it.
struct HomeTakeoverCover: View {
    let takeover: HomeTakeover
    let action: () -> Void

    private var kickerText: String? {
        guard let endsAt = takeover.endsAt else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd · HH:mm"
        formatter.locale = Locale(identifier: "mn_MN")
        return formatter.string(from: endsAt)
    }

    var body: some View {
        Button(action: action) {
            Color.clear
                .containerRelativeFrame(.vertical) { height, _ in
                    min(720, max(180, height * 0.72))
                }
                .overlay(
                    // Optional muted looping cover video; the image is the
                    // poster while loading and the fallback on failure.
                    Group {
                        if let videoURL = takeover.videoURL.flatMap(URL.init(string:)) {
                            LoopingVideoView(url: videoURL, posterURL: takeover.imageURL)
                        } else {
                            CachedImage(urlString: takeover.imageURL, highResolution: true)
                        }
                    }
                )
                .overlay(coverScrim)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: Spacing.xs) {
                            HomeTagBadge(text: "EVENT")
                            if let kickerText {
                                Text(kickerText)
                                    .font(.reflexBody(12))
                                    .tracking(2.6)
                                    .foregroundColor(.white.opacity(0.93))
                            }
                        }
                        .padding(.leading, 3) // mock .ck text-indent 0.22em

                        Text(takeover.title)
                            .font(.reflexHeavy(32))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 11)

                        if let subtitle = takeover.subtitle {
                            Text(subtitle)
                                .font(.reflexBody(13))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.top, 6)
                        }

                        CoverLinkLabel(text: "ДЭЛГЭРЭНГҮЙ")
                            .padding(.top, 16)
                    }
                    .padding(.horizontal, 17)
                    .padding(.bottom, 15)
                }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(takeover.title), дэлгэрэнгүй")
    }
}

// MARK: - Home Product Card (Simplified)
struct HomeProductCard: View {
    let product: Product
    /// Mock .hrail tiles carry just name + price; grids keep the meta line.
    var compact: Bool = false

    var body: some View {
        NavigationLink(destination: ProductDetailView(product: product)) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                // Square imagery, no card chrome (v2). Clear base: CachedImage
                // paints its own surface placeholder, so a fill here would
                // never show.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        HomeProductImageView(image: product.primaryImage)
                    )
                    .overlay(alignment: .topLeading) {
                        if product.hasDiscount, let discount = product.discountPercentage, discount > 0 {
                            SaleBadge(percentage: discount)
                                .padding(Spacing.xs)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        CardHeartButton(product: product)
                            .padding(6)
                    }
                    .clipped()

                // Same shared metadata block as the shop's ProductCard so the
                // grids scale (Dynamic Type) and reskin together. Inner
                // padding because the mosaic tiles are full-bleed. 7pt gap:
                // mock .pc .pr padding-top 3px plus its 1.5 line-height air.
                VStack(alignment: .leading, spacing: 7) {
                    Text(product.name)
                        .productNameStyle()
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)

                    if compact {
                        // Price only (mock .hrail card: nm + pr).
                        HStack(spacing: Spacing.xs) {
                            if product.hasDiscount {
                                Text(product.displaySalePrice ?? "").salePriceStyle()
                            } else {
                                Text(product.displayPrice).priceStyle()
                            }
                        }
                    } else {
                        ProductCardMeta(product: product)
                    }
                }
                .padding(.top, Spacing.xxs)
                .padding(.horizontal, 11)
                .padding(.bottom, 11)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Home Product Image View
struct HomeProductImageView: View {
    let image: ProductImage?

    var body: some View {
        CachedImage(urlString: image?.thumbnailURL ?? image?.url)
    }
}

// MARK: - Pressable Button Style
struct PressableButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, newValue in
                withAnimation(.reflexQuick) {
                    isPressed = newValue
                }
            }
    }
}

// MARK: - Safe Array Access
extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#Preview {
    HomeView()
        .environment(AppState())
}
