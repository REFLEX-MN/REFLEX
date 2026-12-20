import SwiftUI
import REFLEXCore

struct CartView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("checkout_delivery_option") private var selectedDelivery: DeliveryOption = .delivery
    @State private var showCheckout = false
    @State private var cartQuote: CartQuote?

    private var cartItems: [CartItem] {
        appState.cartItems
    }

    private var quoteKey: String {
        CartQuote.key(items: cartItems, delivery: selectedDelivery, userId: appState.currentUser?.id)
    }

    /// Server price with coupons for this exact cart; nil shows local totals.
    private var quote: OrderQuote? {
        cartQuote.quote(for: quoteKey)
    }

    private var subtotal: Decimal {
        quote.map { Decimal($0.subtotal) } ?? cartItems.reduce(0) { $0 + $1.totalPrice }
    }

    private var deliveryFee: Decimal {
        selectedDelivery.fee
    }

    private var total: Decimal {
        quote.map { Decimal($0.total) } ?? subtotal + deliveryFee
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Mock .hdr: "Сагс" heavy left, quiet count right.
                    ScreenHeader(
                        title: "Сагс",
                        note: cartItems.isEmpty ? nil : "\(appState.cartItemCount) бараа"
                    )

                if cartItems.isEmpty {
                    EmptyCartView()
                } else {
                    // Mock layout: items, then the totals + CTA directly
                    // below them — not pinned to the screen bottom. The
                    // explicit VStack kills ScrollView's implicit ~8pt gap
                    // between the items and the .tot hairline (mock has none).
                    ScrollView {
                        VStack(spacing: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(cartItems) { item in
                                    CartItemRow(
                                        item: item,
                                        onRemove: {
                                            removeItem(item)
                                        }
                                    )
                                }
                            }

                            CartBottomSection(
                                selectedDelivery: $selectedDelivery,
                                subtotal: subtotal,
                                deliveryFee: deliveryFee,
                                total: total,
                                quote: quote,
                                onCheckout: { showCheckout = true }
                            )
                        }
                    }
                }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                guard !cartItems.isEmpty else { return }
                await ProductService.shared.fetchProducts()
            }
            .task(id: quoteKey) {
                guard appState.isAuthenticated, !cartItems.isEmpty else {
                    cartQuote = CartQuote(key: quoteKey, quote: nil)
                    return
                }
                await CouponService.shared.refresh()
                let key = quoteKey
                cartQuote = await CartQuote.load(items: cartItems, delivery: selectedDelivery, key: key)
            }
            .onAppear {
                AnalyticsService.trackScreen("Cart")
                if !cartItems.isEmpty {
                    AnalyticsService.trackViewCart(items: cartItems, total: total)
                }
                seedFakeCartIfRequested()
                #if DEBUG
                if DebugFlags.openCheckout {
                    // Give the fake-cart seed a beat to land first.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        showCheckout = true
                    }
                }
                #endif
            }
            // Pushed like every other screen — plain chevron back, no X
            // (Irmuun: "this x is clutter").
            .navigationDestination(isPresented: $showCheckout) {
                CheckoutView(deliveryOption: selectedDelivery)
            }
        }
    }

    /// DEBUG screenshot hook: fills an empty cart with the first two
    /// purchasable catalog items when REFLEX_FAKE_CART=1.
    private func seedFakeCartIfRequested() {
        guard DebugFlags.fakeCart, cartItems.isEmpty else { return }
        Task {
            await ProductService.shared.fetchProducts()
            let purchasable = ProductService.shared.products.filter { product in
                product.sizes.contains { (product.stock[$0.rawValue] ?? 0) > 0 }
            }
            for product in purchasable.prefix(2) {
                if let size = product.sizes.first(where: { (product.stock[$0.rawValue] ?? 0) > 0 }) {
                    appState.addToCart(product: product, size: size)
                }
            }
        }
    }

    private func removeItem(_ item: CartItem) {
        AnalyticsService.trackRemoveFromCart(
            product: item.product,
            size: item.variant.size.rawValue,
            quantity: item.quantity
        )
        withAnimation(.reflexSpring) {
            appState.removeFromCart(itemId: item.id)
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}


// MARK: - Cart Item Row
struct CartItemRow: View {
    @Environment(AppState.self) private var appState
    let item: CartItem
    let onRemove: () -> Void

    private var productImage: ProductImage? {
        // Saved cart lines can outlive their photo URLs. Use current catalog
        // media without changing the saved price, variant, or quantity.
        let currentProduct = ProductService.shared.products.first {
            $0.sourceId == item.product.sourceId || $0.id == item.product.id
        }
        return currentProduct?.mediaItems(for: item.variant.color).first { !$0.isVideo }
            ?? item.product.mediaItems(for: item.variant.color).first { !$0.isVideo }
    }

    var body: some View {
        // Mock .itm: flat hairline row — square photo, name, "41 размер",
        // bordered − 1 + stepper, line price at the trailing edge. No card
        // chrome. Stepping down from 1 removes the line (mock has no ✕).
        HStack(alignment: .top, spacing: Spacing.sm) {
            ProductImageView(
                imageURL: productImage?.url,
                thumbnailURL: productImage?.thumbnailURL
            )
                .frame(width: 69, height: 69)
                .clipped()

            // The mock's 1.5 line-height floats the text ~3pt below the
            // photo top; the text column carries that lead, the photo hugs
            // the 13pt row padding (mock .itm padding 10px).
            VStack(alignment: .leading, spacing: 6) {
                Text(item.product.name)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)

                Text(item.variant.color.map { "\(item.variant.size.rawValue) размер · \($0)" } ?? "\(item.variant.size.rawValue) размер")
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)

                // Preorder items arrive later; the wait shows on the row.
                if let preorder = item.product.displayPreorder {
                    Text("Урьдчилсан · \(preorder.arrivalDeadlineText) дотор ирнэ")
                        .font(.reflexBody(13))
                        .foregroundColor(.textSecondary)
                }

                QuantityStepper(quantity: item.quantity) { newQuantity in
                    withAnimation(.reflexQuick) {
                        appState.updateQuantity(itemId: item.id, quantity: newQuantity)
                    }
                    Haptics.light()
                }
                // 5 + the 6pt stack gap = the mock's 6px margin plus its
                // meta-line lead (render: box 66pt under the row hairline).
                .padding(.top, 5)
            }
            .padding(.top, 3)

            Spacer()

            Text(item.displayTotalPrice)
                .font(.reflexBody(15, weight: .semibold))
                .foregroundColor(.textPrimary)
                .padding(.top, 3)
        }
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.vertical, 13)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

// MARK: - Quantity Stepper
/// Mock .qty: three bordered cells, − / count / +, #2A2A2A separators.
struct QuantityStepper: View {
    let quantity: Int
    let onChange: (Int) -> Void

    /// Mock .qty border is #2A2A2A — the brighter border tone, not the
    /// #1F1F1F hairline (white at 0.16 over black ≈ #2A2A2A, adaptive).
    private var borderTone: Color { Color.textPrimary.opacity(0.16) }

    var body: some View {
        // Mock .qty: one bordered box, − / value / + cells 32pt wide, the
        // value cell fenced by inner dividers, gray signs, white count.
        HStack(spacing: 0) {
            stepperCell("−", color: .textSecondary) { onChange(quantity - 1) }

            Text("\(quantity)")
                .font(.reflexBody(16))
                .foregroundColor(.textPrimary)
                .frame(width: 32, height: 32)
                .overlay(alignment: .leading) {
                    Rectangle().fill(borderTone).frame(width: 1)
                }
                .overlay(alignment: .trailing) {
                    Rectangle().fill(borderTone).frame(width: 1)
                }

            stepperCell("+", color: .textSecondary) { onChange(quantity + 1) }
        }
        .overlay(
            Rectangle().stroke(borderTone, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Тоо ширхэг \(quantity)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(quantity + 1)
            case .decrement: onChange(quantity - 1)
            @unknown default: break
            }
        }
    }

    private func stepperCell(_ symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.reflexBody(16))
                .foregroundColor(color)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Delivery Options
enum DeliveryOption: String, CaseIterable {
    case delivery = "Хүргэлт"
    case pickup = "Дэлгүүрээс авах"

    var icon: String {
        switch self {
        case .delivery: return "truck.box"
        case .pickup: return "storefront"
        }
    }

    var fee: Decimal {
        switch self {
        case .delivery: return 6000
        case .pickup: return 0
        }
    }
}

// MARK: - Cart Bottom Section (Delivery + Summary)
struct CartBottomSection: View {
    @Binding var selectedDelivery: DeliveryOption
    let subtotal: Decimal
    let deliveryFee: Decimal
    let total: Decimal
    /// Coupon quote; adds the red Купон line when it saves money.
    var quote: OrderQuote? = nil
    let onCheckout: () -> Void

    var body: some View {
        // Mock .tot: flat hairline-topped totals block — quiet gray rows for
        // subtotal and delivery, white bold Нийт, then the sharp white CTA.
        VStack(spacing: 0) {
            // Row spacing 10 and the 20pt top inset bake in the mock's 1.5
            // line-height lead (render: first label caps sit 24pt under the
            // hairline, 29pt line pitch).
            VStack(spacing: 10) {
                totalRow("Барааны дүн", subtotal.formattedAsMoney)

                HStack {
                    // Plain gray like the mock; the label still switches
                    // delivery/pickup on tap (Irmuun's call, 2026-09-13).
                    Menu {
                        ForEach(DeliveryOption.allCases, id: \.self) { option in
                            Button {
                                withAnimation(.reflexQuick) {
                                    selectedDelivery = option
                                }
                                Haptics.light()
                            } label: {
                                Text(option == .delivery
                                    ? "\(option.rawValue) · \(option.fee.formattedAsMoney)"
                                    : option.rawValue)
                            }
                        }
                    } label: {
                        Text(selectedDelivery.rawValue)
                            .font(.reflexBody(15))
                            .foregroundColor(.textSecondary)
                    }

                    Spacer()

                    Text(deliveryFee.formattedAsMoney)
                        .font(.reflexBody(15))
                        .foregroundColor(.textSecondary)
                }

                if let quote {
                    CouponSavingsRow(quote: quote)
                }

                HStack {
                    Text("Нийт")
                        .font(.reflexBody(17, weight: .bold))
                        .foregroundColor(.textPrimary)
                    Spacer()
                    Text(total.formattedAsMoney)
                        .font(.reflexBody(17, weight: .bold))
                        .foregroundColor(.textPrimary)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 20)
            .padding(.bottom, 15)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.hairline).frame(height: 1)
            }

            // Mock .cta: sharp full-width white "Худалдан авах". The render
            // draws it 17pt REGULAR in a 58pt bar (the CSS "600 13.5px"
            // shorthand is invalid and falls back to the 14px body face) —
            // and Irmuun locked the render.
            Button(action: onCheckout) {
                Text("Худалдан авах")
                    .font(.reflexBody(17))
                    .foregroundColor(.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 19)
                    .background(Rectangle().fill(Color.accent))
            }
            // Render: CTA top sits 42pt under the Нийт baseline (the CSS
            // 14px margin plus .tot line leads), so 23 on top of the
            // block's 15pt bottom inset.
            .padding(.top, 23)
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, Spacing.md)
        }
        .background(
            Rectangle()
                .fill(Color.backgroundPrimary)
        )
    }

    private func totalRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.reflexBody(15))
                .foregroundColor(.textSecondary)
            Spacer()
            Text(value)
                .font(.reflexBody(15))
                .foregroundColor(.textSecondary)
        }
    }
}

// MARK: - Empty Cart View
struct EmptyCartView: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "bag")
                .font(.system(size: 60, weight: .thin))
                .foregroundColor(.reflexGray)

            Text("Сагс хоосон байна")
                .font(.reflexBody(18, weight: .medium))
                .foregroundColor(.textPrimary)

            Text("Бүтээгдэхүүн нэмэхийн тулд дэлгүүр хэсгээс сонгоно уу")
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xl)
        }
    }
}

#Preview {
    CartView()
        .environment(AppState())
}
