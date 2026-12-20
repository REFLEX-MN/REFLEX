import SwiftUI
import REFLEXCore

struct RevenueSummaryCard: View {
    let overview: AdminDashboardOverview

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("ОРЛОГО")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            Text(Decimal(overview.revenue.paid).formattedAsMoney)
                .font(.reflexDisplay(28, weight: .medium))
                .foregroundColor(.adminTextPrimary)

            HStack(spacing: Spacing.sm) {
                RevenuePill(title: "Нийт", value: overview.revenue.gross, tint: .blue)
                RevenuePill(title: "Буцаалт", value: overview.revenue.refunded, tint: .adminAmber)
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

private struct RevenuePill: View {
    let title: String
    let value: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.reflexBody(11, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            Text(Decimal(value).formattedAsMoney)
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.small)
                .fill(tint.opacity(0.1))
        )
    }
}

struct DashboardStatusSectionCard: View {
    let title: String
    let rows: [DashboardStatusRow]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(title)
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            VStack(spacing: Spacing.sm) {
                ForEach(rows) { row in
                    HStack(spacing: Spacing.sm) {
                        Circle()
                            .fill(row.tint)
                            .frame(width: 10, height: 10)

                        Text(row.title)
                            .font(.reflexBody(13))
                            .foregroundColor(.adminTextPrimary)

                        Spacer()

                        Text("\(row.count)")
                            .font(.reflexBody(13, weight: .semibold))
                            .foregroundColor(.adminTextPrimary)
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
}

struct CatalogHealthCard: View {
    let overview: AdminDashboardOverview

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("КАТАЛОГ")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            HStack(spacing: Spacing.sm) {
                AdminMiniStatCard(title: "Идэвхтэй", value: "\(overview.activeProducts)")
                AdminMiniStatCard(title: "Ноорог", value: "\(overview.draftProducts)")
                AdminMiniStatCard(title: "Архив", value: "\(overview.archivedProducts)")
            }

            HStack(spacing: Spacing.sm) {
                AdminMiniStatCard(title: "Сэтгэгдэл хүлээгдэж буй", value: "\(overview.reviews.pending)")
                AdminMiniStatCard(title: "Зөвшөөрсөн", value: "\(overview.reviews.approved)")
                AdminMiniStatCard(title: "Татгалзсан", value: "\(overview.reviews.rejected)")
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

struct FeedbackOverviewCard: View {
    let overview: AdminDashboardOverview

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                Text("САНАЛ ХҮСЭЛТ")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .tracking(2)

                Spacer()

                NavigationLink(destination: AdminReviewsView()) {
                    Text("Сэтгэгдэл")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminRed)
                }
            }

            HStack(spacing: Spacing.sm) {
                ScorePanel(
                    value: "\(overview.feedback.npsScore)",
                    label: "Үнэлгээ",
                    detail: "\(overview.feedback.npsResponses) хариулт",
                    tint: scoreColor
                )
                ScorePanel(
                    value: "\(overview.feedback.total)",
                    label: "Нийт санал",
                    detail: "Алдаа \(overview.feedback.bugs) • Хүсэлт \(overview.feedback.featureRequests)",
                    tint: .blue
                )
            }

            HStack(spacing: Spacing.sm) {
                AdminMiniStatCard(title: "Ерөнхий", value: "\(overview.feedback.general)")
                AdminMiniStatCard(title: "Алдаа", value: "\(overview.feedback.bugs)")
                AdminMiniStatCard(title: "Хүсэлт", value: "\(overview.feedback.featureRequests)")
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private var scoreColor: Color {
        if overview.feedback.npsScore >= 50 {
            return .adminSuccess
        } else if overview.feedback.npsScore >= 0 {
            return .adminAmber
        }
        return .adminRed
    }
}

private struct ScorePanel: View {
    let value: String
    let label: String
    let detail: String
    let tint: Color

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Text(value)
                .font(.reflexDisplay(30, weight: .medium))
                .foregroundColor(tint)

            Text(label)
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)

            Text(detail)
                .font(.reflexBody(10))
                .foregroundColor(.adminTextSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.small)
                .fill(tint.opacity(0.1))
        )
    }
}

struct DashboardStatusRow: Identifiable {
    let id = UUID()
    let title: String
    let count: Int
    let tint: Color
}

extension AdminDashboardOverview {
    var orderStatusRows: [DashboardStatusRow] {
        [
            DashboardStatusRow(title: "Хүлээгдэж буй", count: ordersByStatus["pending"] ?? 0, tint: .adminAmber),
            DashboardStatusRow(title: "Баталгаажсан", count: ordersByStatus["confirmed"] ?? 0, tint: .blue),
            DashboardStatusRow(title: "Бэлтгэж буй", count: ordersByStatus["processing"] ?? 0, tint: .indigo),
            DashboardStatusRow(title: "Илгээсэн", count: ordersByStatus["shipped"] ?? 0, tint: .purple),
            DashboardStatusRow(title: "Хүргэсэн", count: ordersByStatus["delivered"] ?? 0, tint: .adminSuccess),
            DashboardStatusRow(title: "Цуцалсан", count: ordersByStatus["cancelled"] ?? 0, tint: .adminTextSecondary),
        ]
    }

    var paymentStatusRows: [DashboardStatusRow] {
        [
            DashboardStatusRow(title: "Хүлээгдэж буй", count: paymentsByStatus["pending"] ?? 0, tint: .adminAmber),
            DashboardStatusRow(title: "Төлбөр хүлээж буй", count: paymentsByStatus["awaiting_payment"] ?? 0, tint: .blue),
            DashboardStatusRow(title: "Төлөгдсөн", count: paymentsByStatus["paid"] ?? 0, tint: .adminSuccess),
            DashboardStatusRow(title: "Хугацаа дууссан", count: paymentsByStatus["expired"] ?? 0, tint: .adminTextSecondary),
            DashboardStatusRow(title: "Амжилтгүй", count: paymentsByStatus["failed"] ?? 0, tint: .adminRed),
            DashboardStatusRow(title: "Буцаасан", count: paymentsByStatus["refunded"] ?? 0, tint: .pink),
        ]
    }

    var deliveryStatusRows: [DashboardStatusRow] {
        [
            DashboardStatusRow(title: "Хүлээгдэж буй", count: deliveriesByStatus["pending"] ?? 0, tint: .adminAmber),
            DashboardStatusRow(title: "Дараалалд", count: deliveriesByStatus["queued"] ?? 0, tint: .blue),
            DashboardStatusRow(title: "Илгээгдсэн", count: deliveriesByStatus["sent"] ?? 0, tint: .indigo),
            DashboardStatusRow(title: "Хүргэсэн", count: deliveriesByStatus["delivered"] ?? 0, tint: .adminSuccess),
            DashboardStatusRow(title: "Дахин оролдох", count: deliveriesByStatus["failed_retryable"] ?? 0, tint: .adminAmber),
            DashboardStatusRow(title: "Тасалдсан", count: deliveriesByStatus["failed_terminal"] ?? 0, tint: .adminRed),
            DashboardStatusRow(title: "Цуцалсан", count: deliveriesByStatus["cancelled"] ?? 0, tint: .adminTextSecondary),
        ]
    }
}
