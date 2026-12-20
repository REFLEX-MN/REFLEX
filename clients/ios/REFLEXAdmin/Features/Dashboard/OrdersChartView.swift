import SwiftUI
import REFLEXCore
import Charts

// MARK: - Order Stats Data
struct OrderStatusData: Identifiable {
    let id = UUID()
    let status: OrderStatus
    let count: Int

    var color: Color {
        switch status {
        case .pending: return .adminAmber
        case .confirmed: return .blue
        case .processing: return .indigo
        case .shipped: return .purple
        case .delivered: return .adminSuccess
        case .cancelled: return .adminTextSecondary
        }
    }

    var label: String {
        switch status {
        case .pending: return "Хүлээгдэж буй"
        case .confirmed: return "Баталгаажсан"
        case .processing: return "Бэлтгэж буй"
        case .shipped: return "Илгээсэн"
        case .delivered: return "Хүргэсэн"
        case .cancelled: return "Цуцалсан"
        }
    }
}

// MARK: - Orders Chart View
// Note: DailyOrderData is defined in AdminService.swift
struct OrdersChartView: View {
    let orderStatusCounts: [String: Int]
    let dailyOrderData: [DailyOrderData]

    @State private var animateChart = false

    private var statusData: [OrderStatusData] {
        [
            OrderStatusData(status: .pending, count: orderStatusCounts["pending"] ?? 0),
            OrderStatusData(status: .confirmed, count: orderStatusCounts["confirmed"] ?? 0),
            OrderStatusData(status: .processing, count: orderStatusCounts["processing"] ?? 0),
            OrderStatusData(status: .shipped, count: orderStatusCounts["shipped"] ?? 0),
            OrderStatusData(status: .delivered, count: orderStatusCounts["delivered"] ?? 0),
            OrderStatusData(status: .cancelled, count: orderStatusCounts["cancelled"] ?? 0),
        ]
    }

    private var totalOrders: Int {
        statusData.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            // Header
            HStack {
                Text("ЗАХИАЛГА")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .tracking(2)

                Spacer()

                Text("Сүүлийн 7 хоног")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            HStack(spacing: Spacing.lg) {
                // Pie Chart
                VStack {
                    Chart(statusData) { data in
                        SectorMark(
                            angle: .value("Count", animateChart ? data.count : 0),
                            innerRadius: .ratio(0.6),
                            angularInset: 1.5
                        )
                        .foregroundStyle(data.color)
                        .cornerRadius(4)
                    }
                    .frame(width: 100, height: 100)

                    Text("\(totalOrders)")
                        .font(.reflexDisplay(20, weight: .medium))
                        .foregroundColor(.adminTextPrimary)
                    Text("Нийт")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                }

                // Legend
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    ForEach(statusData) { data in
                        HStack(spacing: Spacing.xs) {
                            Circle()
                                .fill(data.color)
                                .frame(width: 8, height: 8)

                            Text(data.label)
                                .font(.reflexBody(12))
                                .foregroundColor(.adminTextSecondary)

                            Spacer()

                            Text("\(data.count)")
                                .font(.reflexBody(12, weight: .semibold))
                                .foregroundColor(.adminTextPrimary)
                        }
                    }
                }
            }

            Divider()

            // Bar Chart - Daily Orders
            Chart(dailyOrderData) { data in
                BarMark(
                    x: .value("Огноо", data.date, unit: .day),
                    y: .value("Тоо", animateChart ? data.count : 0)
                )
                .foregroundStyle(Color.adminRed.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 7)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(formatDayLabel(date))
                                .font(.reflexBody(10))
                                .foregroundColor(.adminTextSecondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.adminHairline)
                    AxisValueLabel {
                        if let count = value.as(Int.self) {
                            Text("\(count)")
                                .font(.reflexBody(10))
                                .foregroundColor(.adminTextSecondary)
                        }
                    }
                }
            }
            .frame(height: 120)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) {
                animateChart = true
            }
        }
    }

    private func formatDayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E"
        formatter.locale = Locale(identifier: "mn_MN")
        return formatter.string(from: date)
    }

}

#Preview {
    OrdersChartView(
        orderStatusCounts: [
            "pending": 23,
            "confirmed": 15,
            "processing": 19,
            "shipped": 42,
            "delivered": 156,
            "cancelled": 8
        ],
        dailyOrderData: {
            let calendar = Calendar.current
            let today = Date()
            var data: [DailyOrderData] = []
            for i in 0..<7 {
                if let date = calendar.date(byAdding: .day, value: -6 + i, to: today) {
                    data.append(DailyOrderData(date: date, count: Int.random(in: 15...45)))
                }
            }
            return data
        }()
    )
    .padding()
    .background(Color.adminBackground)
}
