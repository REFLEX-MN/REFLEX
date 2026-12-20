import SwiftUI
import REFLEXCore

// MARK: - Order Confirmation View
struct OrderConfirmationView: View {
    let order: Order
    let orderDisplayId: String
    let deliveryOption: DeliveryOption
    let onDone: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Spacer()

            // Success Icon
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.1))
                    .frame(width: 120, height: 120)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.green)
            }
            .scaleEffect(appeared ? 1 : 0.5)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: Spacing.sm) {
                Text("Захиалга амжилттай!")
                    .font(.reflexDisplay(28, weight: .bold))
                    .foregroundColor(.textPrimary)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)

            VStack(spacing: Spacing.xs) {
                Text("Захиалгын дугаар: #\(orderDisplayId.prefix(8).uppercased())")
                    .font(.reflexBody(14))
                    .foregroundColor(.textSecondary)
            }

            VStack(spacing: Spacing.xs) {
                Text("Нийт: \(order.total.formattedAsMoney)")
                    .font(.reflexBody(18, weight: .bold))
                    .foregroundColor(.textPrimary)

                Text(deliveryOption == .delivery ? "Хүргэлтэнд гарах хугацаа: 1-3 хоног" : "Дэлгүүрээс авах боломжтой")
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
            }
            .opacity(appeared ? 1 : 0)

            Spacer()

            Button(action: onDone) {
                Text("ДУУСГАХ")
                    .font(.buttonText)
                    .tracking(2)
                    .foregroundColor(.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.accent)
                    )
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, Spacing.xl)
            .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            withAnimation(.reflexSpring.delay(0.2)) {
                appeared = true
            }
        }
    }
}
