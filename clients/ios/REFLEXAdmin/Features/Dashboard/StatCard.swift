import SwiftUI
import REFLEXCore

struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    var trend: String? = nil
    var trendUp: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(color)

                Spacer()

                if let trend = trend {
                    HStack(spacing: 2) {
                        Image(systemName: trendUp ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 10, weight: .bold))
                        Text(trend)
                            .font(.reflexBody(10, weight: .semibold))
                    }
                    .foregroundColor(trendUp ? .adminSuccess : .adminRed)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.reflexDisplay(24, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(title)
                    .font(.reflexBody(11, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .textCase(.uppercase)
                    .tracking(1)
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

// MARK: - Stats Grid
struct StatsGrid: View {
    let stats: [AdminStat]

    var body: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: Spacing.sm),
            GridItem(.flexible(), spacing: Spacing.sm)
        ], spacing: Spacing.sm) {
            ForEach(stats) { stat in
                StatCard(
                    title: stat.title,
                    value: stat.value,
                    icon: stat.icon,
                    color: stat.color,
                    trend: stat.trend,
                    trendUp: stat.trendUp
                )
            }
        }
    }
}

// MARK: - Admin Stat Model
struct AdminStat: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let icon: String
    let color: Color
    var trend: String? = nil
    var trendUp: Bool = true
}

#Preview {
    VStack(spacing: Spacing.md) {
        StatsGrid(stats: [
            AdminStat(title: "Нийт орлого", value: "4.5M₮", icon: "tugriksign.circle", color: .adminSuccess, trend: "+12%", trendUp: true),
            AdminStat(title: "Захиалга", value: "156", icon: "bag", color: .blue, trend: "+8%", trendUp: true),
            AdminStat(title: "Хүлээгдэж буй", value: "23", icon: "clock", color: .adminAmber),
            AdminStat(title: "Бүтээгдэхүүн", value: "89", icon: "tshirt", color: .purple),
        ])
    }
    .padding()
    .background(Color.adminBackground)
}
