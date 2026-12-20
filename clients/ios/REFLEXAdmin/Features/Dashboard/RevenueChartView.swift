import SwiftUI
import REFLEXCore
import Charts

struct RevenueChartView: View {
    let data: [ChartDataPoint]
    @State private var animateChart = false

    private var totalRevenue: Double {
        data.reduce(0) { $0 + $1.value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ОРЛОГО")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                        .tracking(2)

                    Text(Decimal(totalRevenue).formattedAsMoney)
                        .font(.reflexDisplay(28, weight: .medium))
                        .foregroundColor(.adminTextPrimary)
                }

                Spacer()

                Text("Сүүлийн 7 хоног")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            if data.isEmpty {
                VStack(spacing: Spacing.sm) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(.adminTextSecondary)

                    Text("Сүүлийн 7 хоногт төлөгдсөн захиалга алга")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            } else {
                Chart(data) { point in
                    AreaMark(
                        x: .value("Огноо", point.date),
                        y: .value("Орлого", animateChart ? point.value : 0)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.adminRed.opacity(0.3), Color.adminRed.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Огноо", point.date),
                        y: .value("Орлого", animateChart ? point.value : 0)
                    )
                    .foregroundStyle(Color.adminRed)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                            .foregroundStyle(Color.adminHairline)
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(formatAxisDate(date))
                                    .font(.reflexBody(10))
                                    .foregroundColor(.adminTextSecondary)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                            .foregroundStyle(Color.adminHairline)
                        AxisValueLabel {
                            if let revenue = value.as(Double.self) {
                                Text(formatShortCurrency(revenue))
                                    .font(.reflexBody(10))
                                    .foregroundColor(.adminTextSecondary)
                            }
                        }
                    }
                }
                .frame(height: 180)
                .onAppear {
                    withAnimation(.easeOut(duration: 0.5)) {
                        animateChart = true
                    }
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func formatShortCurrency(_ value: Double) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM", value / 1_000_000)
        } else if value >= 1_000 {
            return String(format: "%.0fK", value / 1_000)
        }
        return String(format: "%.0f", value)
    }

    private func formatAxisDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E"
        return formatter.string(from: date)
    }
}

#Preview {
    RevenueChartView(data: [
        ChartDataPoint(date: Date().addingTimeInterval(-6 * 24 * 3600), value: 120_000),
        ChartDataPoint(date: Date().addingTimeInterval(-5 * 24 * 3600), value: 340_000),
        ChartDataPoint(date: Date().addingTimeInterval(-4 * 24 * 3600), value: 210_000),
        ChartDataPoint(date: Date().addingTimeInterval(-3 * 24 * 3600), value: 480_000),
        ChartDataPoint(date: Date().addingTimeInterval(-2 * 24 * 3600), value: 360_000),
        ChartDataPoint(date: Date().addingTimeInterval(-1 * 24 * 3600), value: 510_000),
        ChartDataPoint(date: Date(), value: 290_000),
    ])
    .padding()
    .background(Color.adminBackground)
}
