import SwiftUI
import REFLEXCore

// Preorder ("Урьдчилсан захиалга") UI: a quiet mark under the product name,
// the P1 confirm sheet that opens on Сагслах (date first, then one line of
// copy), and the checkout notice. Products carry the window in `preorder`
// (nil = normal). Picked by Irmuun 2026-09-13: popup over on-page box.

extension ProductPreorder {
    /// Concrete arrival window from today, "09.27 – 10.04" (or one date when
    /// min == max). The days come from etaMinDays/etaMaxDays.
    var arrivalWindowText: String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd"
        let start = calendar.date(byAdding: .day, value: etaMinDays, to: .now) ?? .now
        let end = calendar.date(byAdding: .day, value: etaMaxDays, to: .now) ?? .now
        return etaMinDays == etaMaxDays
            ? formatter.string(from: end)
            : "\(formatter.string(from: start)) – \(formatter.string(from: end))"
    }

    /// Latest arrival as one date, "10.04 дотор" style value.
    var arrivalDeadlineText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd"
        let end = Calendar.current.date(byAdding: .day, value: etaMaxDays, to: .now) ?? .now
        return formatter.string(from: end)
    }
}

// MARK: - Preorder Mark
/// Quiet mark under the product name: small red square + caps label.
/// Replaced the solid red badge (Irmuun: "ugly").
struct PreorderBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(Color.brandRed)
                .frame(width: 7, height: 7)

            Text("УРЬДЧИЛСАН ЗАХИАЛГА")
                .font(.reflexBody(11, weight: .bold))
                .tracking(1)
                .foregroundColor(.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Урьдчилсан захиалга")
    }
}

// MARK: - Preorder Confirm Sheet
/// P1 mock: bottom sheet shown when Сагслах is tapped on a preorder product.
/// Big arrival dates lead; the CTA completes the add.
struct PreorderSheet: View {
    let preorder: ProductPreorder
    var confirmationTitle: String = "Ойлголоо, сагслах"
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ScrollView {
            sheetContent
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, 27)
                .padding(.bottom, Spacing.md)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background(Color.backgroundPrimary)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.textPrimary.opacity(0.16))
                .frame(height: 1)
        }
    }

    private var sheetContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("УРЬДЧИЛСАН ЗАХИАЛГА")
                .font(.reflexBody(13, weight: .bold))
                .tracking(1.2)
                .foregroundColor(.textSecondary)

            Text(preorder.arrivalWindowText)
                .font(.reflexHeavy(36))
                .foregroundColor(.textPrimary)
                .padding(.top, 10)

            (
                Text("Энэ бараа одоогоор ирээгүй. Төлбөр төлснөөс хойш ")
                + Text("\(preorder.etaText)т").font(.reflexBody(15, weight: .bold)).foregroundColor(.textPrimary)
                + Text(" ирнэ. Ирмэгц танд мэдэгдэнэ.")
            )
            .font(.reflexBody(15))
            .foregroundColor(.textSecondary)
            .lineSpacing(3)
            .padding(.top, 10)

            Button(action: onConfirm) {
                Text(confirmationTitle)
                    .font(.reflexBody(17))
                    .foregroundColor(.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 19)
                    .background(Rectangle().fill(Color.accent))
            }
            .padding(.top, 22)

            Button(action: onCancel) {
                Text("Болих")
                    .font(.reflexBody(15))
                    .foregroundColor(.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
    }
}

// MARK: - Preorder Checkout Notice
/// One quiet hairline box on the payment screen when the order contains
/// preorder items. Informational, not a warning.
struct PreorderCheckoutNotice: View {
    var body: some View {
        Text("Урьдчилсан захиалга: бараа ирсний дараа хүргэнэ.")
            .font(.reflexBody(12))
            .foregroundColor(.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.sm)
            .background(Rectangle().strokeBorder(Color.hairline, lineWidth: 1))
    }
}
