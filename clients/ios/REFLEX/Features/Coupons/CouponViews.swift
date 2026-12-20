import SwiftUI
import REFLEXCore

// MARK: - Claim action
/// Claims a coupon for the signed-in customer. Signed out, it asks the
/// caller to open sign-in instead. Errors become a short toast.
@MainActor
func claimCoupon(_ coupon: Coupon, appState: AppState, needsSignIn: () -> Void) async {
    guard appState.isAuthenticated else {
        needsSignIn()
        return
    }
    guard coupon.canClaim else { return }
    do {
        try await CouponService.shared.claim(coupon)
        Haptics.success()
        appState.showToast("Купон авлаа", type: .success)
    } catch BackendAPIError.unauthenticated {
        needsSignIn()
    } catch is CancellationError {
        // The customer changed during the claim; its result was dropped.
    } catch {
        let message = CouponService.errorCode(from: error)?.message ?? "Купон авч чадсангүй. Дахин оролдоно уу."
        appState.showToast(message, type: .error)
    }
}

// MARK: - Coupon Card Row
/// Mock A2 .cpns: red-bordered cards ("-5,000₮ / 50,000₮-с дээш / [Авах]").
/// Up to three share the width; more scroll sideways.
struct CouponCardRow: View {
    @Environment(AppState.self) private var appState
    let coupons: [Coupon]
    @State private var showAuth = false

    var body: some View {
        Group {
            if coupons.count <= 3 {
                HStack(alignment: .top, spacing: 7) {
                    cards
                }
                .padding(.horizontal, Spacing.screenPadding)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 7) {
                        cards.frame(width: 112)
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                }
            }
        }
        .sheet(isPresented: $showAuth) {
            AuthView().environment(appState)
        }
    }

    private var cards: some View {
        ForEach(coupons) { coupon in
            CouponCard(coupon: coupon) {
                Task { await claimCoupon(coupon, appState: appState) { showAuth = true } }
            }
        }
    }
}

struct CouponCard: View {
    let coupon: Coupon
    let onClaim: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            Text(coupon.headline)
                .font(.reflexBody(17, weight: .heavy))
                .foregroundColor(.brandRed)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            // Non-breaking hyphen: "150,000₮-с" must not wrap before "с".
            Text(coupon.condition.replacingOccurrences(of: "-", with: "\u{2011}"))
                .font(.reflexBody(12))
                .foregroundColor(.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxHeight: .infinity, alignment: .top)

            CouponClaimButton(coupon: coupon, action: onClaim)
                .padding(.top, 3)
        }
        .padding(7)
        .frame(maxWidth: .infinity)
        .overlay(Rectangle().strokeBorder(Color.brandRed, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Red "Авах" bar, or the claimed / sold-out state in its place.
struct CouponClaimButton: View {
    let coupon: Coupon
    var compact = false
    let action: () -> Void

    var body: some View {
        switch coupon.claimStatus {
        case .claimed:
            label("Авсан ✓", ink: .brandRed, fill: .clear)
        case .used:
            label("Ашигласан", ink: .textSecondary, fill: .clear)
        case .none where coupon.soldOut:
            label("Дууссан", ink: .textSecondary, fill: .clear)
        case .none:
            Button(action: action) {
                label("Авах", ink: .white, fill: .brandRed)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Купон авах")
        }
    }

    private func label(_ text: String, ink: Color, fill: Color) -> some View {
        Text(text)
            .font(.reflexBody(compact ? 13 : 12, weight: .bold))
            .foregroundColor(ink)
            .frame(maxWidth: compact ? nil : .infinity)
            .padding(.horizontal, compact ? 10 : 0)
            .padding(.vertical, 3)
            .background(Rectangle().fill(fill))
            .contentShape(Rectangle())
    }
}

// MARK: - Product Coupon Line
/// Mock A1 .cpn: dashed red line under the price, "-10,000₮ купон ·
/// 150,000₮-с дээш" with Авах (or Авсан ✓) at the end.
struct ProductCouponLine: View {
    @Environment(AppState.self) private var appState
    let coupon: Coupon
    @State private var showAuth = false

    private var text: String {
        switch coupon.type {
        case .amountOff: "купон · \(coupon.condition)"
        case .freeDelivery: coupon.minSubtotal > 0
            ? "хүргэлт · \(Decimal(coupon.minSubtotal).formattedAsMoney)-с дээш"
            : "хүргэлтийн купон"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(coupon.type == .amountOff ? coupon.headline : "Үнэгүй")
                .font(.reflexBody(14, weight: .bold))
                .foregroundColor(.brandRed)
                .fixedSize()
            // Narrow split columns wrap to a second line instead of cutting
            // the amount; the non-breaking hyphen keeps "₮-с" together.
            Text(text.replacingOccurrences(of: "-", with: "\u{2011}"))
                .font(.reflexBody(13))
                .foregroundColor(.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            CouponClaimButton(coupon: coupon, compact: true) {
                Task { await claimCoupon(coupon, appState: appState) { showAuth = true } }
            }
            .fixedSize()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .overlay(
            Rectangle().strokeBorder(Color.brandRed, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .sheet(isPresented: $showAuth) {
            AuthView().environment(appState)
        }
    }
}

// MARK: - Coupon Total Row
/// "Купон" line in the cart and checkout totals: the quote's discount plus
/// any waived delivery, in red.
struct CouponSavingsRow: View {
    let quote: OrderQuote

    var body: some View {
        let saved = quote.discount + quote.waivedDelivery
        if saved > 0 {
            HStack {
                Text("Купон")
                    .font(.reflexBody(15))
                    .foregroundColor(.brandRed)
                Spacer()
                Text("-\(Decimal(saved).formattedAsMoney)")
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.brandRed)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Cart Quote
extension Array where Element == CartItem {
    /// Cart lines as the checkout and quote request items.
    var checkoutRequestItems: [QPayCheckoutItemRequest] {
        map {
            QPayCheckoutItemRequest(
                productId: $0.product.sourceId,
                size: $0.variant.size.rawValue,
                quantity: $0.quantity,
                color: $0.variant.color
            )
        }
    }
}

/// App-side helpers for `CartQuote` (REFLEXCore), which ties a quote to the
/// exact cart, delivery choice, customer and claimed coupons it priced.
extension CartQuote {
    @MainActor
    static func key(items: [CartItem], delivery: DeliveryOption, userId: String?, retry: Int = 0) -> String {
        let lines = items.checkoutRequestItems.map { "\($0.productId)/\($0.size)/\($0.quantity)/\($0.color ?? "")" }
        let claimed = CouponService.shared.coupons.filter { $0.claimStatus == .claimed }.map(\.id)
        return ([userId ?? "-", delivery.rawValue, "\(retry)"] + lines + claimed).joined(separator: "|")
    }

    /// Prices the cart and always settles: `quote` is nil when signed out,
    /// the cart is empty, or the backend has no quote route yet.
    @MainActor
    static func load(items: [CartItem], delivery: DeliveryOption, key: String) async -> CartQuote {
        let quote = await CouponService.shared.quote(
            items: items.checkoutRequestItems,
            deliveryOption: delivery == .delivery ? "delivery" : "pickup"
        )
        return CartQuote(key: key, quote: quote)
    }
}
