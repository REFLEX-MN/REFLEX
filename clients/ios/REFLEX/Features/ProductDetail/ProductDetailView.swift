import SwiftUI
import AVKit
import REFLEXCore

struct ProductDetailView: View {
    let product: Product
    var namespace: Namespace.ID? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var selectedSize: ProductSize?
    @State private var selectedColor: String?
    @State private var selectedImageIndex = 0
    @State private var showAddedToCart = false
    @State private var appeared = false
    @State private var shouldShakeSize = false
    @State private var showPreorderSheet = false
    @State private var preorderDelivery: DeliveryOption?
    @State private var keyboardIsVisible = false
    // Direct purchases keep their item and receiving method separate from the cart.
    @State private var buyNowItem: CartItem?
    @State private var buyNowDelivery: DeliveryOption = .delivery
    @State private var showBuyNowCheckout = false
    @AppStorage("checkout_delivery_option") private var checkoutDelivery: DeliveryOption = .delivery
    @Namespace private var localNamespace

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = min(1200, geometry.size.width)
            let usesSplitLayout = contentWidth >= 700
            // Leave short windows room to scroll both options and actions.
            let usesInlinePurchaseControls = usesSplitLayout || geometry.size.height < 360
            let mediaWidth = usesSplitLayout ? (contentWidth - Spacing.lg) * 0.52 : min(600, contentWidth)
            let mediaHeight = usesSplitLayout
                ? max(100, min(760, mediaWidth * 1.08, geometry.size.height - 44))
                : max(80, min(560, mediaWidth * 1.2, geometry.size.height * 0.5 - 44))
            // AnyLayout changes placement without replacing gallery or detail state.
            let layout = usesSplitLayout
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.lg))
                : AnyLayout(VStackLayout(spacing: 0))

            ZStack(alignment: .bottom) {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    layout {
                        ProductImageGallery(
                            product: product,
                            mediaItems: product.mediaItems(for: selectedColor),
                            selectedIndex: $selectedImageIndex,
                            namespace: namespace ?? localNamespace,
                            height: mediaHeight
                        )
                        .frame(width: mediaWidth)

                        ProductInfoSection(
                            product: product,
                            selectedSize: $selectedSize,
                            selectedColor: $selectedColor,
                            shouldShakeSize: $shouldShakeSize,
                            appeared: appeared,
                            namespace: namespace ?? localNamespace
                        ) {
                            if usesInlinePurchaseControls {
                                purchaseControls()
                                    .padding(.horizontal, -Spacing.screenPadding)
                            }
                        }
                        .frame(maxWidth: usesSplitLayout ? .infinity : 560)
                    }
                    .frame(maxWidth: 1200)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, Spacing.sm)
                }

                if showAddedToCart {
                    AddedToCartToast()
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                navigationControls
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !usesInlinePurchaseControls {
                    purchaseControls(bottomSafeAreaInset: keyboardIsVisible ? 0 : geometry.safeAreaInsets.bottom)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .background(Color.backgroundPrimary)
                }
            }
        }
        .navigationBarHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardIsVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardIsVisible = false
        }
        .onAppear {
            appState.hideTabBar = true
            withAnimation(.reflexSpring.delay(0.2)) {
                appeared = true
            }
            // Preselect the first in-stock size (locked design shows a chip
            // selected by default) so the CTAs are live on arrival.
            if selectedSize == nil {
                selectedSize = product.sizes.first { (product.stock[$0.rawValue] ?? 0) > 0 }
            }
            // Record product view for recently viewed section
            RecentlyViewedService.shared.recordView(productId: product.id)
            // Analytics: track product view
            AnalyticsService.trackViewProduct(product)
            #if DEBUG
            if DebugFlags.openPreorderSheet, product.displayPreorder != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    showPreorderSheet = true
                }
            }
            if DebugFlags.openBuyNow {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    handleBuyNowTapped()
                }
            }
            #endif
        }
        .onDisappear {
            appState.hideTabBar = false
        }
        .onChange(of: selectedColor) { _, _ in
            selectedImageIndex = 0
        }
        .navigationDestination(isPresented: $showBuyNowCheckout) {
            if let item = buyNowItem {
                CheckoutView(deliveryOption: buyNowDelivery, buyNowItem: item)
            }
        }
        .sheet(isPresented: $showPreorderSheet) {
            if let preorder = product.displayPreorder {
                PreorderSheet(
                    preorder: preorder,
                    confirmationTitle: preorderDelivery == nil ? "Ойлголоо, сагслах" : "Үргэлжлүүлэх",
                    onConfirm: {
                        showPreorderSheet = false
                        if let delivery = preorderDelivery {
                            openDirectCheckout(delivery: delivery)
                        } else if let size = purchasableSize() {
                            performAddToCart(size: size)
                        }
                    },
                    onCancel: { showPreorderSheet = false }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(0)
                .presentationBackground(Color.backgroundPrimary)
            }
        }
    }

    private func purchaseControls(bottomSafeAreaInset: CGFloat = 0) -> some View {
        AddToCartBar(
            product: product,
            selectedSize: selectedSize,
            selectedColor: selectedColor,
            onAddToCart: handleAddTapped,
            onBuyNow: handleBuyNowTapped,
            onPickup: { handleDirectPurchase(delivery: .pickup) },
            onSizeNotSelected: triggerSizeShake,
            bottomSafeAreaInset: bottomSafeAreaInset
        )
    }

    private var navigationControls: some View {
        HStack {
            Button {
                withAnimation(.reflexSpring) {
                    dismiss()
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.45), radius: 3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Буцах")

            Spacer()

            Button {
                let wasAlreadyFavorite = appState.isFavorite(productId: product.id)
                withAnimation(.reflexQuick) {
                    appState.toggleFavorite(productId: product.id)
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if wasAlreadyFavorite {
                    AnalyticsService.trackRemoveFromWishlist(productId: product.id.uuidString)
                } else {
                    AnalyticsService.trackAddToWishlist(product: product)
                }
            } label: {
                // Saved chip (Irmuun's pick, 2026-09-13): sharp rectangle in
                // the sale-badge language — solid red once saved, quiet
                // scrim square while unsaved.
                let saved = appState.isFavorite(productId: product.id)
                Image(systemName: saved ? "heart.fill" : "heart")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        Rectangle().fill(saved ? Color.brandRed : Color.black.opacity(0.38))
                    )
                    .padding(8) // invisible tap-target growth
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(appState.isFavorite(productId: product.id) ? "Хадгалснаас хасах" : "Хадгалах")
        }
        .padding(.horizontal, Spacing.xs)
        .background(Color.backgroundPrimary)
    }

    // All purchase actions require an available size and a chosen color.
    private func purchasableSize() -> ProductSize? {
        guard let size = selectedSize else {
            triggerSizeShake()
            return nil
        }
        // A refreshed product can sell out the size that was already picked.
        guard product.variants.first(where: { $0.size == size })?.isInStock == true else {
            selectedSize = nil
            triggerSizeShake()
            return nil
        }
        guard product.colors.count <= 1 || selectedColor != nil else {
            triggerSizeShake()
            return nil
        }
        return size
    }

    private func handleBuyNowTapped() {
        handleDirectPurchase(delivery: checkoutDelivery)
    }

    private func handleDirectPurchase(delivery: DeliveryOption) {
        guard purchasableSize() != nil else { return }
        if product.displayPreorder != nil {
            preorderDelivery = delivery
            showPreorderSheet = true
        } else {
            openDirectCheckout(delivery: delivery)
        }
    }

    private func openDirectCheckout(delivery: DeliveryOption) {
        guard let size = purchasableSize() else { return }
        guard let item = appState.makeCartItem(
            product: product, size: size, color: selectedColor ?? product.colors.first
        ) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        buyNowItem = item
        buyNowDelivery = delivery
        showBuyNowCheckout = true
    }

    private func handleAddTapped() {
        guard let size = purchasableSize() else { return }

        // Preorder confirms through the P1 sheet; its CTA completes the add.
        if product.displayPreorder != nil {
            preorderDelivery = nil
            showPreorderSheet = true
        } else {
            performAddToCart(size: size)
        }
    }

    private func performAddToCart(size: ProductSize) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        appState.addToCart(product: product, size: size, color: selectedColor ?? product.colors.first)

        // Analytics: track add to cart
        AnalyticsService.trackAddToCart(product: product, size: size.rawValue)

        withAnimation(.reflexSpring) {
            showAddedToCart = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(.reflexSmooth) {
                showAddedToCart = false
            }
        }
    }

    private func triggerSizeShake() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        withAnimation(.default) {
            shouldShakeSize = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            shouldShakeSize = false
        }
    }
}

// MARK: - Image Gallery
struct ProductImageGallery: View {
    let product: Product
    let mediaItems: [ProductImage]
    @Binding var selectedIndex: Int
    let namespace: Namespace.ID
    let height: CGFloat

    // Product-level videoUrl renders as one extra page after the photos:
    // muted, autoplaying, looping; tap toggles sound; the first image is the
    // poster while it loads.
    private var galleryVideoURL: URL? {
        guard let raw = product.videoURL, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    private var pageCount: Int {
        mediaItems.count + (galleryVideoURL != nil ? 1 : 0)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedIndex) {
                ForEach(mediaItems.indices, id: \.self) { index in
                    ProductMediaPage(media: mediaItems[index])
                        .tag(index)
                }

                if let galleryVideoURL {
                    LoopingVideoView(
                        url: galleryVideoURL,
                        posterURL: product.primaryImage?.thumbnailURL ?? product.primaryImage?.url,
                        isActive: selectedIndex == mediaItems.count,
                        allowsSoundToggle: true
                    )
                    .tag(mediaItems.count)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: height)
            .clipped()
            .matchedGeometryEffect(id: "image-\(product.id)", in: namespace)

            // Mock .gal .dots: thin white bars, no pill background.
            if pageCount > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        Rectangle()
                            .fill(index == selectedIndex ? Color.white : Color.white.opacity(0.35))
                            .frame(width: 17, height: 2)
                            .animation(.reflexQuick, value: selectedIndex)
                    }
                }
                .padding(.bottom, 10)
            }
        }
    }
}

struct ProductMediaPage: View {
    let media: ProductImage

    var body: some View {
        ZStack {
            if media.isVideo, let url = URL(string: media.url) {
                VideoPlayer(player: AVPlayer(url: url))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                            .padding(Spacing.lg)
                    }
            } else {
                ProductImageView(
                    imageURL: media.url,
                    thumbnailURL: media.thumbnailURL,
                    highResolution: true
                )
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

// MARK: - Product Info Section
struct ProductInfoSection<PurchaseControls: View>: View {
    let product: Product
    @Binding var selectedSize: ProductSize?
    @Binding var selectedColor: String?
    @Binding var shouldShakeSize: Bool
    let appeared: Bool
    let namespace: Namespace.ID
    @ViewBuilder let purchaseControls: () -> PurchaseControls
    @State private var isDescriptionExpanded = true
    @State private var isReviewsExpanded = false
    @State private var reviewSummary = "Үнэлгээ, сэтгэгдэл харах"
    @State private var similarProducts: [Product] = []
    @State private var couponService = CouponService.shared

    private var statsLine: String? {
        let parts = [
            product.displayRating.map { "★\($0) (\(product.ratingCount))" },
            product.soldCount > 0 ? "\(product.soldCount) зарагдсан" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The best claimable or claimed coupon this price reaches.
    private var couponOffer: Coupon? {
        couponService.offeredCoupons.bestOffer(forPrice: product.effectivePrice)
    }

    private var sizeGuideKind: ProductSizeGuideKind? {
        if product.sizes.contains(where: \.isShoeSize) || product.categoryId == "shoes" {
            return .shoes
        }
        if product.sizes.contains(where: \.isApparelSize) {
            return .apparel
        }
        return nil
    }

    private var descriptionSummary: String {
        let normalized = product.description.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !normalized.isEmpty else { return "Дэлгэрэнгүй мэдээлэл үзэх" }

        if let punctuationIndex = normalized.firstIndex(where: { [".", "!", "?"].contains(String($0)) }) {
            let sentence = String(normalized[...punctuationIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            return sentence.count > 90 ? String(sentence.prefix(90)) + "..." : sentence
        }

        return normalized.count > 90 ? String(normalized.prefix(90)) + "..." : normalized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            // Mock .pd + .sizes run together with no hairline between them:
            // 12px pad above the name, 10px price→chips (≈16pt each).
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: 4) {
                    // Mock A1 .pr: red sale price, struck old price, -N%.
                    HStack(alignment: .center, spacing: 7) {
                        if product.hasDiscount {
                            Text(product.displaySalePrice ?? "")
                                .font(.reflexBody(23, weight: .heavy))
                                .foregroundColor(.brandRed)

                            Text(product.displayPrice)
                                .font(.reflexBody(15))
                                .foregroundColor(.textSecondary)
                                .strikethrough()

                            if let discount = product.discountPercentage {
                                SaleBadge(percentage: discount, fontSize: 11)
                            }
                        } else {
                            Text(product.displayPrice)
                                .font(.reflexBody(23, weight: .heavy))
                                .foregroundColor(.textPrimary)
                        }
                    }

                    Text(product.name)
                        .font(.reflexBody(17, weight: .semibold))
                        .foregroundColor(.textPrimary)
                        .matchedGeometryEffect(id: "name-\(product.id)", in: namespace)
                        .padding(.top, 2)

                    // Preorder mark under the title (mock: badge beside the name).
                    if product.displayPreorder != nil {
                        PreorderBadge()
                    }

                    // Mock A1 .meta: "★4.8 (126) · 340 зарагдсан", each part
                    // only when it is above zero.
                    if let statsLine {
                        Text(statsLine)
                            .font(.reflexBody(14))
                            .foregroundColor(.textSecondary)
                    }

                    if let coupon = couponOffer {
                        ProductCouponLine(coupon: coupon)
                            .padding(.top, 6)
                    }
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)
                .animation(.reflexSpring.delay(0.1), value: appeared)

                // Size Selector
                SizeSelectorView(
                    product: product,
                    variants: product.variants,
                    selectedSize: $selectedSize,
                    shouldShake: $shouldShakeSize
                )
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)
                .animation(.reflexSpring.delay(0.2), value: appeared)
            }

            if product.colors.count > 1 {
                ColorSelectorView(
                    colors: product.colors,
                    selectedColor: $selectedColor,
                    shouldShake: $shouldShakeSize
                )
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)
                .animation(.reflexSpring.delay(0.25), value: appeared)
            }

            purchaseControls()

            // The product video lives in the gallery as its own page.
            Divider()

            // Description
            CollapsibleProductSection(
                title: "ДЭЛГЭРЭНГҮЙ",
                summary: descriptionSummary,
                isExpanded: $isDescriptionExpanded,
                onToggle: { expanded in
                    AnalyticsService.trackProductDetailSectionToggled(section: "description", expanded: expanded)
                }
            ) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text(product.description)
                        .font(.reflexBody(14))
                        .foregroundColor(.textPrimary)
                        .lineSpacing(4)

                    // Size guide lives here, out of the mock's clean sizes row.
                    if let guideKind = sizeGuideKind {
                        SizeGuideButton(product: product, guideKind: guideKind)
                    }
                }
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)
            .animation(.reflexSpring.delay(0.3), value: appeared)

            // Reviews Section
            CollapsibleProductSection(
                title: "ҮНЭЛГЭЭ & СЭТГЭГДЭЛ",
                summary: reviewSummary,
                isExpanded: $isReviewsExpanded,
                onToggle: { expanded in
                    AnalyticsService.trackProductDetailSectionToggled(section: "reviews", expanded: expanded)
                }
            ) {
                ProductReviewsSection(
                    productId: product.sourceId,
                    showsHeader: false,
                    onSummaryChanged: { summary in
                        reviewSummary = summary
                    }
                )
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)
            .animation(.reflexSpring.delay(0.5), value: appeared)

            // Similar products (GET /v1/catalog/products/{id}/similar)
            if !similarProducts.isEmpty {
                SimilarProductsSection(products: similarProducts)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 20)
                    .animation(.reflexSpring.delay(0.6), value: appeared)
            }
        }
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.top, Spacing.md) // mock .pd: 12px top pad ≈ 15pt
        .task(id: product.sourceId) {
            // Seed the reviews summary from the catalog aggregate so it reads
            // right before the review list request returns.
            if let rating = product.displayRating {
                reviewSummary = "\(rating) ★ · \(product.ratingCount) сэтгэгдэл"
            }
            async let summaryLoad: Void = loadReviewSummary()
            async let similarLoad = ProductService.shared.fetchSimilarProducts(productId: product.sourceId)
            async let couponLoad: Void = couponService.refresh()
            let (_, similar, _) = await (summaryLoad, similarLoad, couponLoad)
            similarProducts = similar
        }
    }

    private func loadReviewSummary() async {
        do {
            let stats = try await FeedbackService.shared.fetchReviewStats(productId: product.sourceId)
            await MainActor.run {
                if stats.totalReviews > 0 {
                    reviewSummary = "\(stats.formattedAverageRating) ★ · \(stats.totalReviews) сэтгэгдэл"
                } else {
                    reviewSummary = "Үнэлгээ, сэтгэгдэл харах"
                }
            }
        } catch {
            await MainActor.run {
                reviewSummary = "Үнэлгээ, сэтгэгдэл харах"
            }
        }
    }
}

// MARK: - Collapsible Product Section
struct CollapsibleProductSection<Content: View>: View {
    let title: String
    let summary: String
    @Binding var isExpanded: Bool
    var onToggle: (Bool) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Button {
                withAnimation(.reflexQuick) {
                    isExpanded.toggle()
                }
                onToggle(isExpanded)
            } label: {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    HStack(spacing: Spacing.sm) {
                        Text(title)
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.textSecondary)
                            .tracking(2)

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.textSecondary)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }

                    Text(summary)
                        .font(.reflexBody(13))
                        .foregroundColor(.textSecondary)
                        .lineLimit(2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        // Flat v2 layout: sections sit directly on the black background,
        // separated by the surrounding hairline dividers.
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Similar Products Section
/// Horizontal rail fed by GET /v1/catalog/products/{id}/similar.
/// Callers hide it entirely when the response is empty.
struct SimilarProductsSection: View {
    let products: [Product]

    var body: some View {
        // Mock .sec sits 8px (+ leading ≈ 13pt) above the rail.
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Mock .sec: tiny caps gray label.
            Text("ТӨСТЭЙ БАРАА")
                .font(.reflexBody(12, weight: .semibold))
                .foregroundColor(.textSecondary)
                .tracking(1.4)

            // Full-bleed hairline rail of compact name+price tiles,
            // escaping the section's screen padding.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 1) {
                    ForEach(products) { product in
                        HomeProductCard(product: product, compact: true)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                CustomerCatalogLayout.railTileWidth(in: width)
                            }
                            .background(Color.backgroundPrimary)
                    }
                }
                .background(Color.hairline)
            }
            .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
            .padding(.horizontal, -Spacing.screenPadding)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Төстэй бараа")
    }
}

// MARK: - Color Selector
struct ColorSelectorView: View {
    let colors: [String]
    @Binding var selectedColor: String?
    @Binding var shouldShake: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("ӨНГӨ")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.textSecondary)
                .tracking(2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    ForEach(colors, id: \.self) { color in
                        ColorChoiceButton(
                            name: color,
                            isSelected: selectedColor == color
                        ) {
                            withAnimation(.reflexQuick) {
                                selectedColor = color
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    }
                }
            }

            if selectedColor == nil {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 13, weight: .medium))
                    Text("Өнгө сонгоно уу")
                        .font(.reflexBody(13, weight: .medium))
                }
                .foregroundColor(.destructive)
                .padding(.top, 4)
                .offset(x: shouldShake ? -10 : 0)
                .animation(
                    shouldShake ?
                        Animation.default
                            .repeatCount(4, autoreverses: true)
                            .speed(6) :
                        .default,
                    value: shouldShake
                )
            }
        }
    }
}

struct ColorChoiceButton: View {
    let name: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        // Same sharp border-only chip language as the size chips: #2A2A2A
        // border, white border when selected, no fills or pill chrome.
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                Circle()
                    .fill(swiftUIColor(for: name))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().stroke(Color.textPrimary.opacity(0.2), lineWidth: 1))

                Text(name)
                    .font(.reflexBody(15, weight: .semibold))
            }
            .foregroundColor(.textPrimary)
            .padding(.horizontal, Spacing.sm)
            .frame(height: 40)
            .background(
                Rectangle()
                    .stroke(
                        isSelected ? Color.textPrimary : Color.textPrimary.opacity(0.16),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) өнгө")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func swiftUIColor(for value: String) -> Color {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "black", "хар": return .black
        case "white", "цагаан": return .white
        case "red", "улаан": return .red
        case "orange", "улбар шар": return .orange
        case "blue", "цэнхэр": return .blue
        case "navy", "хар хөх": return Color(red: 0.04, green: 0.10, blue: 0.24)
        case "green", "ногоон": return .green
        case "yellow", "шар": return .yellow
        case "brown", "бор": return .brown
        case "beige", "шаргал": return Color(red: 0.74, green: 0.64, blue: 0.49)
        case "gray", "grey", "саарал": return .gray
        case "pink", "ягаан": return .pink
        case "purple", "нил ягаан": return .purple
        default: return .backgroundSecondary
        }
    }
}

// MARK: - Size Selector
struct SizeSelectorView: View {
    let product: Product
    let variants: [ProductVariant]
    @Binding var selectedSize: ProductSize?
    @Binding var shouldShake: Bool
    @Environment(AppState.self) private var appState
    @State private var stockAlerts = StockAlertService.shared
    @State private var showAuthSheet = false
    @State private var togglingAlertSizes: Set<ProductSize> = []

    private var availableSizes: [ProductSize] {
        ProductSize.allCases.filter { size in
            variants.contains { $0.size == size }
        }
    }

    private var outOfStockSizes: [ProductSize] {
        availableSizes.filter { size in
            variants.first { $0.size == size }?.isInStock != true
        }
    }

    private var sizeGuideKind: ProductSizeGuideKind? {
        if product.sizes.contains(where: \.isShoeSize) || product.categoryId == "shoes" {
            return .shoes
        }

        if product.sizes.contains(where: \.isApparelSize) {
            return .apparel
        }

        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Mock .sizes: one wrapping row of chips right under the price —
            // size chips (struck-through when sold out) plus a red-bordered
            // "42 · Мэдэгдэх" alert chip per sold-out size. No label rows.
            FlowLayout(spacing: 9) {
                ForEach(availableSizes, id: \.self) { size in
                    let variant = variants.first { $0.size == size }
                    let isSelected = selectedSize == size

                    SizeButton(
                        size: size,
                        isSelected: isSelected,
                        isAvailable: variant?.isInStock == true,
                        isLowStock: variant?.isLowStock ?? false
                    ) {
                        guard variant?.isInStock == true else { return }
                        withAnimation(.reflexQuick) {
                            selectedSize = size
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }

                ForEach(outOfStockSizes, id: \.self) { size in
                    StockAlertChip(
                        size: size,
                        isActive: stockAlerts.hasAlert(productId: product.sourceId, size: size.rawValue),
                        isBusy: togglingAlertSizes.contains(size),
                        onToggle: { toggleStockAlert(for: size) }
                    )
                }
            }

            // Show size prompt when none selected
            if selectedSize == nil {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 13, weight: .medium))
                    Text("Хэмжээ сонгоно уу")
                        .font(.reflexBody(13, weight: .medium))
                }
                .foregroundColor(.destructive)
                .padding(.top, 4)
                .offset(x: shouldShake ? -10 : 0)
                .animation(
                    shouldShake ?
                        Animation.default
                            .repeatCount(4, autoreverses: true)
                            .speed(6) :
                        .default,
                    value: shouldShake
                )
            }
        }
        .task(id: appState.isAuthenticated) {
            if appState.isAuthenticated {
                await stockAlerts.hydrate()
            }
        }
        .sheet(isPresented: $showAuthSheet) {
            AuthView()
                .environment(appState)
        }
    }

    private func toggleStockAlert(for size: ProductSize) {
        guard appState.isAuthenticated else {
            showAuthSheet = true
            return
        }
        guard !togglingAlertSizes.contains(size) else { return }

        let isActive = stockAlerts.hasAlert(productId: product.sourceId, size: size.rawValue)
        togglingAlertSizes.insert(size)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            defer { togglingAlertSizes.remove(size) }
            do {
                if isActive {
                    try await stockAlerts.removeAlert(productId: product.sourceId, size: size.rawValue)
                } else {
                    try await stockAlerts.addAlert(productId: product.sourceId, size: size.rawValue)
                }
            } catch {
                appState.showToast("Мэдэгдэл тохируулж чадсангүй. Дахин оролдоно уу.", type: .error)
            }
        }
    }
}

// MARK: - Stock Alert Chip
/// Mock .chip.alert: red-bordered "42 · Мэдэгдэх" chip in the sizes row.
/// Armed reads "42 · Мэдэгдэнэ".
struct StockAlertChip: View {
    let size: ProductSize
    let isActive: Bool
    let isBusy: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            Text("\(size.rawValue) · \(isActive ? "Мэдэгдэнэ" : "Мэдэгдэх")")
                .font(.reflexBody(15, weight: .semibold))
                .foregroundColor(.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Rectangle().strokeBorder(Color.brandRed, lineWidth: 1))
                .opacity(isBusy ? 0.5 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(isActive ? "\(size.rawValue) хэмжээ ирэхэд мэдэгдэнэ" : "\(size.rawValue) хэмжээ ирэхэд мэдэгдэх")
    }
}

struct SizeButton: View {
    let size: ProductSize
    let isSelected: Bool
    let isAvailable: Bool
    let isLowStock: Bool
    let action: () -> Void

    var body: some View {
        // Locked v2.1 size chip (mock .chip): sharp rectangle, border-only.
        // #2A2A2A border normally (textPrimary 16%, same as the search
        // field), primary ink when selected, struck-through gray when sold
        // out. No fills, no orange — red is reserved for the armed
        // stock-alert chip.
        Button(action: action) {
            ZStack {
                Rectangle()
                    .fill(Color.clear)
                    .overlay(
                        Rectangle()
                            .stroke(
                                isSelected ? Color.textPrimary : Color.textPrimary.opacity(0.16),
                                lineWidth: 1
                            )
                    )

                Text(size.rawValue)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(isAvailable ? .textPrimary : .textDisabled)
                    .strikethrough(!isAvailable, color: .textDisabled)
            }
            .frame(width: buttonWidth, height: 40) // mock .chip: 44px wide → 54pt, ~33px tall → 40pt
        }
        .disabled(!isAvailable)
        .accessibilityLabel("\(size.rawValue) хэмжээ\(isLowStock ? ", цөөн үлдсэн" : "")")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var buttonWidth: CGFloat {
        switch size.rawValue.count {
        case 0...2:
            return 54
        case 3...4:
            return 64
        default:
            return 76
        }
    }
}

// MARK: - Low Stock Badge (for product cards)
struct LowStockBadge: View {
    let count: Int

    var body: some View {
        // Quiet urgency: white ink on black scrim, sharp corners. Orange is
        // outside the locked palette; red stays reserved for sale/alerts.
        Text("Зөвхөн \(count) үлдсэн")
            .font(.reflexBody(10, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Rectangle().fill(Color.black.opacity(0.55)))
            .accessibilityLabel("\(count) ширхэг үлдсэн")
    }
}

// MARK: - Add to Cart Bar
struct AddToCartBar: View {
    let product: Product
    let selectedSize: ProductSize?
    let selectedColor: String?
    let onAddToCart: () -> Void
    let onBuyNow: () -> Void
    let onPickup: () -> Void
    var onSizeNotSelected: (() -> Void)? = nil
    var bottomSafeAreaInset: CGFloat = 0

    @State private var isPickupPressed = false
    @State private var isBuyPressed = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            // Side by side (Irmuun picked mock B): pickup left, buy right.
            HStack(spacing: Spacing.sm) {
                cta("Дэлгүүрээс авах", filled: false, isPressed: $isPickupPressed, action: onPickup)
                    .accessibilityIdentifier("product-pickup")
                cta(product.displayPreorder == nil ? "Шууд авах" : "Урьдчилж захиалах",
                    filled: true, isPressed: $isBuyPressed, action: onBuyNow)
                    .accessibilityIdentifier("product-buy-now")
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, Spacing.sm)

            Button(action: onAddToCart) {
                Text("Сагсанд нэмэх")
                    .font(.reflexBody(14))
                    .underline()
                    .foregroundColor(.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("product-add-to-cart")
        }
        // Sit lower: the link reaches into the home-indicator area instead of
        // stacking a full tap row on top of it (Irmuun: buttons sat too high).
        // A zero local inset or an open keyboard leaves the full row above it.
        .padding(.bottom, -min(22, max(0, bottomSafeAreaInset)))
        .background(
            Rectangle()
                .fill(Color.backgroundPrimary)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func cta(_ title: String, filled: Bool, isPressed: Binding<Bool>, action: @escaping () -> Void) -> some View {
        Button {
            if selectedSize != nil {
                action()
            } else {
                onSizeNotSelected?()
            }
        } label: {
            Text(title)
                .font(.reflexBody(16))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .foregroundColor(filled ? .onAccent : .textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, Spacing.xs)
                .padding(.vertical, 4)
                .background(Rectangle().fill(filled ? Color.accent : Color.clear))
                .overlay(Rectangle().stroke(Color.textPrimary, lineWidth: filled ? 0 : 1))
                .scaleEffect(isPressed.wrappedValue ? 0.95 : 1.0)
        }
        .buttonStyle(PressableButtonStyle(isPressed: isPressed))
    }
}

// MARK: - Added to Cart Toast
struct AddedToCartToast: View {
    var body: some View {
        VStack {
            HStack(spacing: Spacing.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.success)

                Text("Сагсанд нэмэгдлээ")
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.textPrimary)
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.md)
            .background(
                Capsule()
                    .fill(Color.surface)
                    .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
            )
            .padding(.top, 60)

            Spacer()
        }
    }
}

#Preview {
    ProductDetailView(product: Product.samples[0])
        .environment(AppState())
}
