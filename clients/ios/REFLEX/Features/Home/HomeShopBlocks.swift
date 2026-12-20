import SwiftUI
import REFLEXCore

// Building blocks of the A1 "Marketplace classic" home: search bar, category
// tabs, promo strip, round category icons, flash-sale rail and the endless
// "Танд зориулсан" feed with quick add.

// MARK: - Search Header
/// Sticky top: "R" mark, a search field that opens the Хайх tab, then the
/// category tabs over a hairline.
struct HomeSearchHeader: View {
    @Environment(AppState.self) private var appState
    let tabs: [HomeCategoryTab]
    @Binding var selectedTabId: String

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("R")
                    .font(.reflexWordmark(22))
                    .foregroundColor(.textPrimary)
                    .accessibilityHidden(true)

                Button {
                    appState.selectedTab = .search
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .regular))
                        Text("Хайх")
                            .font(.reflexBody(14))
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .overlay(Rectangle().strokeBorder(Color.textPrimary.opacity(0.2), lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Хайх")
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, 8)

            if tabs.count > 1 {
                HomeCategoryTabs(tabs: tabs, selectedTabId: $selectedTabId)
            }
        }
        .background(Color.backgroundPrimary.ignoresSafeArea(edges: .top))
    }
}

/// One entry in the home category tabs ("Бүгд", "Шинэ", then catalog categories).
struct HomeCategoryTab: Identifiable, Hashable {
    let id: String
    let title: String
}

/// Mock .tabs: gray labels, the selected one white and bold with a 2pt white underline.
struct HomeCategoryTabs: View {
    let tabs: [HomeCategoryTab]
    @Binding var selectedTabId: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(tabs) { tab in
                    let isSelected = tab.id == selectedTabId
                    Button {
                        selectedTabId = tab.id
                        Haptics.light()
                    } label: {
                        Text(tab.title)
                            .font(.reflexBody(14, weight: isSelected ? .bold : .regular))
                            .foregroundColor(isSelected ? .textPrimary : .textSecondary)
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) {
                                if isSelected {
                                    Rectangle().fill(Color.textPrimary).frame(height: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

// MARK: - Promo Strip
/// Mock .strip: one quiet line, delivery fee left and the best coupon right (red).
struct HomePromoStrip: View {
    let deliveryFee: Decimal
    let couponNote: String?

    var body: some View {
        HStack {
            Text("Хүргэлт \(deliveryFee.formattedAsMoney)")
                .foregroundColor(.textPrimary)
            Spacer(minLength: 8)
            if let couponNote {
                Text(couponNote)
                    .foregroundColor(.brandRed)
                    .lineLimit(1)
            }
        }
        .font(.reflexBody(13))
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.vertical, 7)
        .background(Color.surface)
    }
}

// MARK: - Category Circles
/// Mock .circ: round photos with the category name under them. The photo is
/// the category image, else the first product photo in that category.
struct HomeCategoryCircles: View {
    @Environment(AppState.self) private var appState
    let categories: [Category]
    let photoFor: (Category) -> String?

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 62, maximum: 90), spacing: 4, alignment: .top)],
            spacing: 10
        ) {
            ForEach(categories) { category in
                Button {
                    appState.navigateToShop(categoryId: category.id)
                } label: {
                    VStack(spacing: 4) {
                        CachedImage(urlString: photoFor(category))
                            .frame(width: 54, height: 54)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))

                        Text(category.name.capitalized(with: Locale(identifier: "mn_MN")))
                            .font(.reflexBody(11.5))
                            .foregroundColor(.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(category.name)
            }
        }
        .padding(.horizontal, 12)
    }
}

// MARK: - Section Title
/// Mock .sec: bold caps label left, optional trailing view (the timer).
struct HomeBlockTitle<Trailing: View>: View {
    let title: String
    var color: Color = .textPrimary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.reflexBody(14.5, weight: .heavy))
                .tracking(0.3)
                .foregroundColor(color)
            Spacer()
            trailing()
        }
        .padding(.horizontal, Spacing.screenPadding)
    }
}

extension HomeBlockTitle where Trailing == EmptyView {
    init(title: String, color: Color = .textPrimary) {
        self.init(title: title, color: color) { EmptyView() }
    }
}

// MARK: - Flash Sale
/// "ФЛАШ ХЯМДРАЛ" rail. Shown only while some product has a future
/// `saleEndsAt`; the timer counts to the soonest end and redraws its text
/// once a second.
struct FlashSaleRail: View {
    let products: [Product]
    let endsAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeBlockTitle(title: "ФЛАШ ХЯМДРАЛ", color: .brandRed) {
                FlashCountdown(endsAt: endsAt)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 7) {
                    ForEach(products) { product in
                        FlashSaleTile(product: product)
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
            }
        }
    }
}

/// "02:14:38" in white boxes. TimelineView redraws only this text each second.
struct FlashCountdown: View {
    let endsAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(endsAt.timeIntervalSince(context.date)))
            let parts = [left / 3600, (left % 3600) / 60, left % 60]
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, value in
                    if index > 0 {
                        Text(":").font(.reflexBody(13, weight: .bold))
                    }
                    Text(String(format: "%02d", value))
                        .font(.reflexBody(13, weight: .bold).monospacedDigit())
                        .foregroundColor(.onAccent)
                        .padding(.horizontal, 3)
                        .background(Rectangle().fill(Color.accent))
                }
            }
            .foregroundColor(.textPrimary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Дуусахад \(parts[0]) цаг \(parts[1]) минут үлдсэн")
        }
    }
}

/// Mock .mini: photo with -N%, red price, then a sold bar when we know sales.
struct FlashSaleTile: View {
    let product: Product

    /// Share of units sold, from soldCount and current stock. nil when unknown.
    private var soldShare: Double? {
        guard product.soldCount > 0 else { return nil }
        let inStock = product.stock.values.reduce(0) { $0 + max(0, $1) }
        return Double(product.soldCount) / Double(product.soldCount + inStock)
    }

    var body: some View {
        NavigationLink(destination: ProductDetailView(product: product)) {
            VStack(alignment: .leading, spacing: 4) {
                Color.clear
                    .frame(width: 93, height: 118)
                    .overlay(HomeProductImageView(image: product.primaryImage))
                    .overlay(alignment: .topLeading) {
                        if let discount = product.discountPercentage {
                            SaleBadge(percentage: discount)
                        }
                    }
                    .clipped()

                Text(product.displaySalePrice ?? product.displayPrice)
                    .font(.reflexBody(14, weight: .heavy))
                    .foregroundColor(.brandRed)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let soldShare {
                    Rectangle()
                        .fill(Color.textPrimary.opacity(0.16))
                        .frame(height: 3)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.brandRed).frame(width: 93 * soldShare)
                        }
                    Text("\(Int((soldShare * 100).rounded()))% зарагдсан")
                        .font(.reflexBody(11))
                        .foregroundColor(.textSecondary)
                }
            }
            .frame(width: 93, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(product.name), \(product.displaySalePrice ?? product.displayPrice)")
    }
}

// MARK: - For You Feed
/// Endless "Танд зориулсан" grid: two columns on phones, more on wide
/// windows. Shows `limit` items and asks for more when the last one appears.
struct ForYouFeed: View {
    let products: [Product]
    let limit: Int
    let onReachEnd: () -> Void
    let onQuickAdd: (Product) -> Void

    var body: some View {
        let visible = Array(products.prefix(limit))
        CustomerProductGrid(allowedColumnCounts: [2, 3, 4, 5, 6], spacing: 7) { _ in
            ForEach(visible) { product in
                FeedProductCard(product: product, onQuickAdd: onQuickAdd)
                    .onAppear {
                        if product.id == visible.last?.id { onReachEnd() }
                    }
            }
        }
        .padding(.horizontal, 10)
    }
}

/// Mock A1 .cd: portrait photo with -N% and a round "+", name, red sale
/// price with the old one struck, then rating and sold count when known.
struct FeedProductCard: View {
    let product: Product
    let onQuickAdd: (Product) -> Void

    private var isSoldOut: Bool {
        product.stock.values.reduce(0, +) <= 0
    }

    private var statsLine: String? {
        let parts = [
            product.displayRating.map { "★\($0) (\(product.ratingCount))" },
            product.soldCount > 0 ? "\(product.soldCount) зарагдсан" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationLink(destination: ProductDetailView(product: product)) {
            VStack(alignment: .leading, spacing: 4) {
                Color.clear
                    .aspectRatio(4.0 / 5.0, contentMode: .fit)
                    .overlay(HomeProductImageView(image: product.primaryImage))
                    .overlay(alignment: .topLeading) {
                        if let discount = product.discountPercentage {
                            SaleBadge(percentage: discount)
                                .padding(.top, 7)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        CardHeartButton(product: product)
                            .padding(2)
                    }
                    .clipped()
                    // Outside the clip so the tap target can grow past the photo edge.
                    .overlay(alignment: .bottomTrailing) {
                        if !isSoldOut, product.displayPreorder == nil {
                            QuickAddButton { onQuickAdd(product) }
                        }
                    }

                Text(product.name)
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)
                    .padding(.top, 2)

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if isSoldOut {
                        Text("Дууссан")
                            .font(.reflexBody(13))
                            .foregroundColor(.textSecondary)
                    } else if product.hasDiscount {
                        Text(product.displaySalePrice ?? "")
                            .font(.reflexBody(15, weight: .heavy))
                            .foregroundColor(.brandRed)
                        Text(product.displayPrice)
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                            .strikethrough()
                    } else {
                        Text(product.displayPrice)
                            .font(.reflexBody(15, weight: .heavy))
                            .foregroundColor(.textPrimary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if let statsLine {
                    Text(statsLine)
                        .font(.reflexBody(11.5))
                        .foregroundColor(.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(product.name), \(product.displaySalePrice ?? product.displayPrice)")
    }
}

/// Mock .cd .add: small round "+" on the photo's bottom-right corner.
struct QuickAddButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.black.opacity(0.6)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                .padding(7)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Сагсанд хурдан нэмэх")
    }
}

// MARK: - Quick Add Sheet
/// Small sheet from the feed "+": photo, price, color and size, then Сагслах.
struct QuickAddSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let product: Product
    @State private var selectedSize: ProductSize?
    @State private var selectedColor: String?

    private var sizes: [ProductSize] {
        ProductSize.sortedByDisplayOrder(product.sizes)
    }

    private func inStock(_ size: ProductSize) -> Bool {
        (product.stock[size.rawValue] ?? 0) > 0
    }

    private var canAdd: Bool {
        guard let selectedSize, inStock(selectedSize) else { return false }
        return product.colors.count <= 1 || selectedColor != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(alignment: .top, spacing: Spacing.sm) {
                CachedImage(urlString: product.mediaItems(for: selectedColor).first { !$0.isVideo }?.url)
                    .frame(width: 64, height: 80)
                    .clipped()

                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name)
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.textPrimary)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(product.displaySalePrice ?? product.displayPrice)
                            .font(.reflexBody(17, weight: .heavy))
                            .foregroundColor(product.hasDiscount ? .brandRed : .textPrimary)
                        if product.hasDiscount {
                            Text(product.displayPrice)
                                .font(.reflexBody(13))
                                .foregroundColor(.textSecondary)
                                .strikethrough()
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            if product.colors.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.xs) {
                        ForEach(product.colors, id: \.self) { color in
                            ColorChoiceButton(name: color, isSelected: selectedColor == color) {
                                selectedColor = color
                            }
                        }
                    }
                }
            }

            FlowLayout(spacing: 9) {
                ForEach(sizes, id: \.self) { size in
                    SizeButton(
                        size: size,
                        isSelected: selectedSize == size,
                        isAvailable: inStock(size),
                        isLowStock: (1...3).contains(product.stock[size.rawValue] ?? 0)
                    ) {
                        selectedSize = size
                    }
                }
            }

            Button(action: add) {
                Text("Сагслах")
                    .font(.reflexBody(17, weight: .semibold))
                    .foregroundColor(canAdd ? .white : .textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Rectangle().fill(canAdd ? Color.brandRed : Color.surface))
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
        }
        .padding(Spacing.screenPadding)
        .onAppear {
            selectedSize = sizes.first(where: inStock)
            if product.colors.count == 1 { selectedColor = product.colors.first }
        }
    }

    private func add() {
        guard canAdd, let size = selectedSize else { return }
        appState.addToCart(product: product, size: size, color: selectedColor ?? product.colors.first)
        AnalyticsService.trackAddToCart(product: product, size: size.rawValue)
        Haptics.success()
        appState.showToast("Сагсанд нэмлээ", type: .success)
        dismiss()
    }
}
