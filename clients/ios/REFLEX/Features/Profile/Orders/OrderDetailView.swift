import SwiftUI
import REFLEXCore

/// Mock dim ink #555: timeline timestamps (.ts). Fixed value — the mock only
/// locks the dark scheme, and #555 still reads fine on white.
private let dimInk = Color(white: 1.0 / 3.0)

struct OrderDetailView: View {
    let order: Order
    @Environment(\.dismiss) private var dismiss

    /// Real status history from GET /v1/orders/{id}/timeline. When the
    /// request fails we fall back to the synthesized local timeline.
    @State private var timeline: OrderTimeline?
    @State private var timelineFailed = false

    /// Mock .oh status line: "Хүргэлтэнд гарсан · 2026.09.06" — the latest
    /// done timeline step and its date (date only, no time). Falls back to
    /// the order's own status + created date until the timeline arrives.
    private var headerStatusLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "mn_MN")
        formatter.dateFormat = "yyyy.MM.dd"
        if let current = timeline?.steps.last(where: \.done), let at = current.at {
            return "\(current.type.displayName(isPickup: order.isPickup)) · \(formatter.string(from: at))"
        }
        return "\(order.status.displayName(isPickup: order.isPickup)) · \(formatter.string(from: order.createdAt))"
    }

    private var trackingStatus: OrderTrackingStatus {
        switch order.status {
        case .pending: return .pending
        case .confirmed: return .confirmed
        case .processing: return .processing
        case .shipped: return .shipped
        case .delivered: return .delivered
        case .cancelled: return .cancelled
        }
    }

    private var statusDescription: String {
        if order.isPickup {
            switch order.status {
            case .pending:
                return "Захиалга хүлээн авсан. Баталгаажуулах шатанд байна."
            case .confirmed:
                return "Төлбөр баталгаажсан. Дэлгүүрээс авах захиалгыг бэлтгэж эхэллээ."
            case .processing:
                return "Таны захиалгыг дэлгүүрээс авахад бэлдэж байна."
            case .shipped:
                return "Захиалга дэлгүүр дээр очиж авахад бэлэн боллоо."
            case .delivered:
                return "Захиалга дэлгүүрээс амжилттай авсан байна."
            case .cancelled:
                return "Захиалга цуцлагдсан байна."
            }
        } else {
            switch order.status {
            case .pending:
                return "Захиалга хүлээн авсан. Баталгаажуулах шатанд байна."
            case .confirmed:
                return "Төлөв баталгаажсан. Бэлтгэл рүү шилжлээ."
            case .processing:
                return "Таны захиалгыг бэлтгэж байна."
            case .shipped:
                return "Захиалга хүргэлтэнд гарсан."
            case .delivered:
                return "Захиалга амжилттай хүргэгдсэн."
            case .cancelled:
                return "Захиалга цуцлагдсан байна."
            }
        }
    }

    private var deliveryProviderStatusLabel: String? {
        guard !order.isPickup,
              let externalStatus = order.deliveryStatusExternal?.trimmingCharacters(in: .whitespacesAndNewlines),
              !externalStatus.isEmpty else {
            return nil
        }

        switch externalStatus.lowercased() {
        case "pending", "queued":
            return "Хүргэлтийн мэдээлэл бүртгэгдэж байна."
        case "sent":
            return "Захиалга курьерт шилжсэн байна."
        case "delivered":
            return "Хүргэлт амжилттай дууссан байна."
        case "failed_retryable", "failed_terminal", "cancelled":
            return "Хүргэлтийн мэдээллийг шалгаж байна. Шаардлагатай бол үйлчилгээний ажилтан холбогдоно."
        default:
            return nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Mock .oh: "#24081" heavy, status · date quiet beneath,
                // 8pt under the status line (padding 16px 14px 6px).
                VStack(alignment: .leading, spacing: 2) {
                    Text("#\(order.shortDisplayId)")
                        .font(.reflexHeavy(20))
                        .foregroundColor(.textPrimary)
                    Text(headerStatusLine)
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, 20)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)

                if let deliveryProviderStatusLabel {
                    Text(deliveryProviderStatusLabel)
                        .font(.reflexBody(13))
                        .foregroundColor(.textSecondary)
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.bottom, Spacing.sm)
                }

                // Mock .tl timeline, flat on the background.
                Group {
                    if let timeline {
                        OrderTimelineView(timeline: timeline, isPickup: order.isPickup)
                    } else if timelineFailed {
                        // Synthesized fallback when the timeline request fails.
                        if order.isPickup {
                            PickupOrderTrackingTimeline(currentStatus: trackingStatus)
                        } else {
                            OrderTrackingTimeline(
                                currentStatus: trackingStatus,
                                statusHistory: [
                                    OrderStatusHistoryItem(status: .pending, timestamp: order.createdAt)
                                ]
                            )
                        }
                    } else {
                        ProgressView()
                            .tint(.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.md)
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, Spacing.sm)
                // Steps carry their own 22pt tail; 8pt more lands the mock's
                // 30pt from the last timestamp to the item hairline.
                .padding(.bottom, 8)

                // Mock .itm rows: flat, each with a top hairline only (no
                // line under the last item), price under the meta.
                VStack(spacing: 0) {
                    ForEach(order.items, id: \.productId) { item in
                        HStack(alignment: .top, spacing: Spacing.sm) {
                            ZStack {
                                CachedImage(urlString: item.productImageURL)
                                if item.productImageURL == nil {
                                    Image(systemName: "photo")
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundColor(.textSecondary)
                                }
                            }
                            .frame(width: 69, height: 69)
                            .clipped()

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.productName)
                                    .font(.reflexBody(15.5, weight: .semibold))
                                    .foregroundColor(.textPrimary)
                                Text("\(item.size) размер · \(item.quantity)ш")
                                    .font(.reflexBody(13.5))
                                    .foregroundColor(.textSecondary)
                                Text(item.price.formattedAsMoney)
                                    .font(.reflexBody(15.5, weight: .semibold))
                                    .foregroundColor(.textPrimary)
                                    .padding(.top, 2)
                            }

                            Spacer()
                        }
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.vertical, 12)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.hairline).frame(height: 1)
                        }
                    }
                }

            }
        }
        .background(Color.backgroundPrimary)
        // Mock Захиалга = header + timeline + items only. Plain chevron
        // back, no system circle chrome.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            PlainNavButton {
                dismiss()
            }
        }
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: Spacing.tabBarHeight + Spacing.md)
        }
        .task(id: order.id) {
            #if DEBUG
            if DebugFlags.fakeOrder {
                timeline = .reflexDemo(orderId: order.id)
                return
            }
            #endif
            do {
                timeline = try await OrderService.shared.fetchOrderTimeline(orderId: order.id)
            } catch {
                timelineFailed = true
            }
        }
    }
}

// MARK: - Order Timeline (v2 endpoint)
/// Vertical status timeline from GET /v1/orders/{id}/timeline. Done steps are
/// white; the latest done step carries the brand-red live dot (gray for
/// terminal branches); future steps stay textSecondary.
private struct OrderTimelineView: View {
    let timeline: OrderTimeline
    let isPickup: Bool

    private var activeIndex: Int? {
        timeline.steps.lastIndex(where: \.done)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(timeline.steps.enumerated()), id: \.offset) { index, step in
                OrderTimelineStepRow(
                    step: step,
                    isPickup: isPickup,
                    isActive: index == activeIndex,
                    nextStepDone: index + 1 < timeline.steps.count && timeline.steps[index + 1].done,
                    isLast: index == timeline.steps.count - 1
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Захиалгын явц")
    }
}

private struct OrderTimelineStepRow: View {
    let step: OrderTimelineStep
    let isPickup: Bool
    let isActive: Bool
    let nextStepDone: Bool
    let isLast: Bool

    /// Live (latest done) step dot is brand red; terminal branches go gray.
    private var dotColor: Color {
        guard step.done else { return .clear }
        if isActive {
            return step.type.isTerminalBranch ? .destructive : .brandRed
        }
        return .textPrimary
    }

    private var labelColor: Color {
        step.done ? .textPrimary : .textSecondary
    }

    private var formattedDate: String {
        guard let at = step.at else { return "Төлөвлөгдөөгүй" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd HH:mm"
        formatter.locale = Locale(identifier: "mn_MN")
        return formatter.string(from: at)
    }

    var body: some View {
        // Mock .tl row: 11pt dot (white done, red current, dim pending), a
        // 1.5pt rail (white behind done steps), 16pt label (color-only
        // emphasis, no bold — mock titles are all w400), #555 timestamp.
        HStack(alignment: .top, spacing: Spacing.md) {
            VStack(spacing: 0) {
                Circle()
                    .fill(step.done ? dotColor : Color.hairline)
                    .frame(width: 11, height: 11)
                    .padding(.top, 5)

                if !isLast {
                    Rectangle()
                        .fill(nextStepDone ? Color.textPrimary : Color.hairline)
                        .frame(width: 1.5)
                        .frame(minHeight: 32)
                }
            }

            // 4pt gap and 22pt tail (not the raw CSS 14px): the mock's
            // line-height 1.5 leading folds in so steps pitch at 60.5pt.
            VStack(alignment: .leading, spacing: 4) {
                Text(step.type.displayName(isPickup: isPickup))
                    .font(.reflexBody(16))
                    .foregroundColor(labelColor)

                Text(formattedDate)
                    .font(.reflexBody(13))
                    .foregroundColor(dimInk)
            }
            .padding(.bottom, 22)

            Spacer()
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(step.type.displayName(isPickup: isPickup))\(step.done ? ", дууссан" : ", хүлээгдэж буй")")
    }
}

private struct PickupOrderTrackingTimeline: View {
    let currentStatus: OrderTrackingStatus

    private var steps: [PickupTimelineStep] {
        if currentStatus == .cancelled {
            return [
                PickupTimelineStep(status: .pending, title: "Хүлээгдэж байна", message: "Захиалга бүртгэгдсэн байна."),
                PickupTimelineStep(status: .confirmed, title: "Баталгаажсан", message: "Төлбөр шалгагдаж дууслаа."),
                PickupTimelineStep(status: .processing, title: "Бэлтгэж байна", message: "Дэлгүүрээс авах захиалгыг бэлдэж байна."),
                PickupTimelineStep(status: .cancelled, title: "Цуцлагдсан", message: "Захиалга цуцлагдсан байна.", icon: "xmark.circle")
            ]
        }

        return [
            PickupTimelineStep(status: .pending, title: "Хүлээгдэж байна", message: "Захиалга бүртгэгдсэн байна."),
            PickupTimelineStep(status: .confirmed, title: "Баталгаажсан", message: "Төлбөр шалгагдаж дууслаа."),
            PickupTimelineStep(status: .processing, title: "Бэлтгэж байна", message: "Дэлгүүрээс авах захиалгыг бэлдэж байна."),
            PickupTimelineStep(status: .shipped, title: "Авахад бэлэн", message: "Захиалга дэлгүүр дээр очиж авахад бэлэн боллоо.", icon: "storefront"),
            PickupTimelineStep(status: .delivered, title: "Авч дууссан", message: "Захиалгыг дэлгүүрээс авсан байна.", icon: "checkmark.seal.fill")
        ]
    }

    private var currentStepIndex: Int {
        steps.firstIndex(where: { $0.status == currentStatus }) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.status) { index, step in
                PickupTimelineRow(
                    step: step,
                    isCompleted: index < currentStepIndex,
                    isCurrent: index == currentStepIndex,
                    isLast: index == steps.count - 1
                )
            }
        }
        .accessibilityLabel("Дэлгүүрээс авах захиалгын явц")
    }
}

private struct PickupTimelineStep {
    let status: OrderTrackingStatus
    let title: String
    let message: String
    let icon: String

    init(status: OrderTrackingStatus, title: String, message: String, icon: String? = nil) {
        self.status = status
        self.title = title
        self.message = message
        self.icon = icon ?? status.icon
    }
}

private struct PickupTimelineRow: View {
    let step: PickupTimelineStep
    let isCompleted: Bool
    let isCurrent: Bool
    let isLast: Bool

    private var stepColor: Color {
        if isCompleted || isCurrent {
            return step.status.color
        }
        return .reflexGray.opacity(0.3)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(stepColor.opacity(0.15))
                        .frame(width: 36, height: 36)

                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(stepColor)
                    } else {
                        Image(systemName: step.icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(isCurrent ? stepColor : .reflexGray.opacity(0.5))
                    }
                }

                if !isLast {
                    Rectangle()
                        .fill(isCompleted ? stepColor : .reflexGray.opacity(0.2))
                        .frame(width: 2, height: 40)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(step.title)
                    .font(.reflexBody(15, weight: isCurrent ? .semibold : .regular))
                    .foregroundColor(isCompleted || isCurrent ? .textPrimary : .textSecondary)

                if isCurrent {
                    Text(step.message)
                        .font(.reflexBody(13))
                        .foregroundColor(step.status.color)
                        .padding(.top, 2)
                }
            }
            .padding(.bottom, isLast ? 0 : Spacing.sm)

            Spacer()
        }
    }
}
