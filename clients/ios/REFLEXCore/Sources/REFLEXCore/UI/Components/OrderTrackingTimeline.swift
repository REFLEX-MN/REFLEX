import SwiftUI

// MARK: - Order Status
public enum OrderTrackingStatus: String, CaseIterable {
    case pending = "Хүлээгдэж байна"
    case confirmed = "Баталгаажсан"
    case processing = "Бэлтгэж байна"
    case shipped = "Илгээсэн"
    case delivered = "Хүргэгдсэн"
    case cancelled = "Цуцлагдсан"

    public var icon: String {
        switch self {
        case .pending: return "clock"
        case .confirmed: return "checkmark.circle"
        case .processing: return "shippingbox"
        case .shipped: return "truck.box"
        case .delivered: return "checkmark.seal.fill"
        case .cancelled: return "xmark.circle"
        }
    }

    public var color: Color {
        switch self {
        case .pending: return .orange
        case .confirmed: return .blue
        case .processing: return .purple
        case .shipped: return .teal
        case .delivered: return .green
        case .cancelled: return .destructive // gray, never red (v2.1)
        }
    }

    /// Standard progress steps (excluding cancelled)
    public static var progressSteps: [OrderTrackingStatus] {
        [.pending, .confirmed, .processing, .shipped, .delivered]
    }
}

// MARK: - Order Tracking Timeline
public struct OrderTrackingTimeline: View {
    public let currentStatus: OrderTrackingStatus
    public let statusHistory: [OrderStatusHistoryItem]

    public init(currentStatus: OrderTrackingStatus, statusHistory: [OrderStatusHistoryItem] = []) {
        self.currentStatus = currentStatus
        self.statusHistory = statusHistory
    }

    private var steps: [OrderTrackingStatus] {
        if currentStatus == .cancelled {
            return [.pending, .confirmed, .processing, .cancelled]
        }
        return OrderTrackingStatus.progressSteps
    }

    private var currentStepIndex: Int {
        steps.firstIndex(of: currentStatus) ?? 0
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, status in
                TimelineStep(
                    status: status,
                    isCompleted: index < currentStepIndex,
                    isCurrent: status == currentStatus,
                    isLast: index == steps.count - 1,
                    timestamp: statusHistory.first { $0.status == status }?.timestamp
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Захиалгын явц")
    }
}

// MARK: - Timeline Step
public struct TimelineStep: View {
    public let status: OrderTrackingStatus
    public let isCompleted: Bool
    public let isCurrent: Bool
    public let isLast: Bool
    public let timestamp: Date?

    private var stepColor: Color {
        if isCompleted || isCurrent {
            return status.color
        }
        return .reflexGray.opacity(0.3)
    }

    public var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            // Timeline indicator
            VStack(spacing: 0) {
                // Circle
                ZStack {
                    Circle()
                        .fill(stepColor.opacity(0.15))
                        .frame(width: 36, height: 36)

                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(stepColor)
                    } else {
                        Image(systemName: status.icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(isCurrent ? stepColor : .reflexGray.opacity(0.5))
                    }
                }

                // Connector line
                if !isLast {
                    Rectangle()
                        .fill(isCompleted ? stepColor : .reflexGray.opacity(0.2))
                        .frame(width: 2, height: 40)
                }
            }

            // Content
            VStack(alignment: .leading, spacing: 4) {
                Text(status.rawValue)
                    .font(.reflexBody(15, weight: isCurrent ? .semibold : .regular))
                    .foregroundColor(isCompleted || isCurrent ? .textPrimary : .textSecondary)

                if let timestamp = timestamp {
                    Text(formatDate(timestamp))
                        .font(.reflexBody(12))
                        .foregroundColor(.textSecondary)
                }

                if isCurrent {
                    Text(currentStatusMessage)
                        .font(.reflexBody(13))
                        .foregroundColor(status.color)
                        .padding(.top, 2)
                }
            }
            .padding(.bottom, isLast ? 0 : Spacing.sm)

            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(status.rawValue), \(isCompleted ? "дууссан" : isCurrent ? "одоогийн" : "хүлээгдэж буй")")
    }

    private var currentStatusMessage: String {
        switch status {
        case .pending:
            return "Захиалга баталгаажихыг хүлээж байна"
        case .confirmed:
            return "Захиалга амжилттай баталгаажлаа"
        case .processing:
            return "Таны захиалгыг бэлтгэж байна"
        case .shipped:
            return "Захиалга хүргэлтэнд гарлаа"
        case .delivered:
            return "Захиалга амжилттай хүргэгдлээ"
        case .cancelled:
            return "Захиалга цуцлагдсан"
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        formatter.locale = Locale(identifier: "mn_MN")
        return formatter.string(from: date)
    }
}

// MARK: - Order Status History Item
public struct OrderStatusHistoryItem {
    public let status: OrderTrackingStatus
    public let timestamp: Date

    public init(status: OrderTrackingStatus, timestamp: Date) {
        self.status = status
        self.timestamp = timestamp
    }
}

// MARK: - Compact Timeline (for order list cards)
public struct CompactOrderTimeline: View {
    public let currentStatus: OrderTrackingStatus

    private var steps: [OrderTrackingStatus] {
        if currentStatus == .cancelled {
            return [.pending, .confirmed, .processing, .cancelled]
        }
        return OrderTrackingStatus.progressSteps
    }

    private var currentStepIndex: Int {
        steps.firstIndex(of: currentStatus) ?? 0
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, status in
                Circle()
                    .fill(index <= currentStepIndex ? status.color : .reflexGray.opacity(0.3))
                    .frame(width: 8, height: 8)

                if index < steps.count - 1 {
                    Rectangle()
                        .fill(index < currentStepIndex ? steps[index + 1].color : .reflexGray.opacity(0.3))
                        .frame(width: 16, height: 2)
                }
            }
        }
        .accessibilityLabel("Захиалгын явц: \(currentStatus.rawValue)")
    }
}

// MARK: - Estimated Delivery View
public struct EstimatedDeliveryView: View {
    public let estimatedDate: Date

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM сарын dd"
        formatter.locale = Locale(identifier: "mn_MN")
        return formatter.string(from: estimatedDate)
    }

    private var daysRemaining: Int {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day], from: Date(), to: estimatedDate)
        return max(0, components.day ?? 0)
    }

    public var body: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.15))
                    .frame(width: 44, height: 44)

                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 18))
                    .foregroundColor(.green)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Хүргэх хугацаа")
                    .font(.reflexBody(12))
                    .foregroundColor(.textSecondary)

                Text(formattedDate)
                    .font(.reflexBody(16, weight: .semibold))
                    .foregroundColor(.textPrimary)

                if daysRemaining > 0 {
                    Text("\(daysRemaining) хоног үлдсэн")
                        .font(.reflexBody(12))
                        .foregroundColor(.green)
                }
            }

            Spacer()
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.backgroundSecondary)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Хүргэх хугацаа: \(formattedDate), \(daysRemaining) хоног үлдсэн")
    }
}

// MARK: - Preview
#Preview("Timeline") {
    VStack(spacing: 32) {
        OrderTrackingTimeline(
            currentStatus: .shipped,
            statusHistory: [
                OrderStatusHistoryItem(status: .pending, timestamp: Date().addingTimeInterval(-86400 * 3)),
                OrderStatusHistoryItem(status: .confirmed, timestamp: Date().addingTimeInterval(-86400 * 2)),
                OrderStatusHistoryItem(status: .processing, timestamp: Date().addingTimeInterval(-86400)),
                OrderStatusHistoryItem(status: .shipped, timestamp: Date())
            ]
        )
        .padding()

        Divider()

        CompactOrderTimeline(currentStatus: .processing)
            .padding()

        EstimatedDeliveryView(estimatedDate: Date().addingTimeInterval(86400 * 2))
            .padding()
    }
}
