import SwiftUI
import REFLEXCore

// MARK: - Product Card
struct ProductCard: View {
    @Environment(AppState.self) private var appState
    let product: Product
    let namespace: Namespace.ID
    @State private var isPressed = false

    var body: some View {
        NavigationLink(destination: ProductDetailView(product: product)) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                // Square imagery, no card chrome (v2). Clear base: CachedImage
                // paints its own surface placeholder, so a fill here would
                // never show.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        ProductImageView(
                            imageURL: product.primaryImage?.url,
                            thumbnailURL: product.primaryImage?.thumbnailURL
                        )
                            .matchedGeometryEffect(id: "image-\(product.id)", in: namespace)
                    )
                    .overlay(alignment: .topLeading) {
                        if product.hasDiscount, let discount = product.discountPercentage, discount > 0 {
                            SaleBadge(percentage: discount)
                                .padding(Spacing.xs)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        // 2pt + the button's own 6pt tap padding = the sale
                        // badge's 8pt inset, so both chips align.
                        CardHeartButton(product: product)
                            .padding(2)
                    }
                    .clipped()

                // Inline metadata: name, meta line, price. Inner padding
                // because the mosaic grid is full-bleed with 1px seams. 7pt
                // gap: mock .pc .pr padding-top 3px plus its line-height air.
                VStack(alignment: .leading, spacing: 7) {
                    Text(product.name)
                        .productNameStyle()
                        .lineLimit(1)
                        .matchedGeometryEffect(id: "name-\(product.id)", in: namespace)

                    ProductCardMeta(product: product)
                }
                .padding(.top, Spacing.xxs)
                .padding(.horizontal, 11)
                .padding(.bottom, 11)
            }
            .contentShape(Rectangle())
            .scaleEffect(isPressed ? 0.97 : 1.0)
            .animation(.reflexQuick, value: isPressed)
        }
        .buttonStyle(.plain)
        .onLongPressGesture(minimumDuration: 0.1, pressing: { pressing in
            isPressed = pressing
        }, perform: {})
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(product.name), \(product.displayPrice)")
        .accessibilityHint("Бүтээгдэхүүний дэлгэрэнгүй үзэх")
    }
}

// MARK: - Product Card Metadata
/// Locked-mock card meta (.pc): price line only — no rating/size line. Sale
/// shows the sale price with the old price struck through after it. Sold-out
/// cards (mock FAVORITES) get a gray "Дууссан" line and a gray price.
struct ProductCardMeta: View {
    let product: Product

    private var isSoldOut: Bool {
        product.stock.values.reduce(0, +) == 0
    }

    var body: some View {
        if isSoldOut {
            // 7pt: same ink rhythm as the name→price gap (mock .pr pad 3px
            // plus line air); mock .mt sits between at the same cadence.
            VStack(alignment: .leading, spacing: 7) {
                Text("Дууссан")
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)

                Text(product.displayPrice)
                    .font(.productPrice)
                    .foregroundColor(.textSecondary)
            }
        } else {
            HStack(spacing: Spacing.xs) {
                if product.hasDiscount {
                    Text(product.displaySalePrice ?? "")
                        .salePriceStyle()

                    Text(product.displayPrice)
                        .font(.reflexBody(13))
                        .foregroundColor(.textSecondary)
                        .strikethrough()
                } else {
                    Text(product.displayPrice)
                        .priceStyle()
                }
            }
        }
    }
}

// MARK: - Product Image View with Caching
struct ProductImageView: View {
    let imageURL: String?
    let thumbnailURL: String?
    var highResolution: Bool = false

    var body: some View {
        // The gallery shows the list thumbnail (already cached) until the
        // sharp photo lands.
        CachedImage(
            urlString: highResolution ? imageURL : (thumbnailURL ?? imageURL),
            highResolution: highResolution,
            placeholderURLString: highResolution ? thumbnailURL : nil
        )
            .clipped()
            .accessibilityHidden(true)
    }
}

// MARK: - Card Heart
/// Locked-mock card heart (.hrt): every heart in the mock is `hrt on` — the
/// disc appears ONLY on saved products (red fill) as a state marker; unsaved
/// cards carry no heart. Tapping un-saves (favoriting happens on the product
/// page). Fixed white/black ink: it sits on imagery, not on a theme surface.
struct CardHeartButton: View {
    @Environment(AppState.self) private var appState
    let product: Product

    private var isFavorite: Bool {
        appState.isFavorite(productId: product.id)
    }

    var body: some View {
        if isFavorite {
            heartButton
        }
    }

    private var heartButton: some View {
        Button {
            let wasAlreadyFavorite = isFavorite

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
            // Saved marker (Irmuun's pick, 2026-09-13): sharp red chip with
            // a white heart — the sale-badge language, no scrim disc.
            Image(systemName: "heart.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Rectangle().fill(Color.brandRed))
                .padding(6) // invisible tap-target growth
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFavorite ? "Хадгалснаас хасах" : "Хадгалах")
    }
}

// MARK: - Sale Badge
/// The REFLEX "-N%" price-drop badge: sharp brand-red rectangle with white
/// ink (v2.1). One of the only sanctioned red surfaces.
struct SaleBadge: View {
    let percentage: Int
    var fontSize: CGFloat = 11

    var body: some View {
        Text("-\(percentage)%")
            .font(.reflexBody(fontSize, weight: .bold))
            .tracking(0.5)
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Rectangle().fill(Color.brandRed))
            .accessibilityLabel("\(percentage) хувийн хямдрал")
    }
}
