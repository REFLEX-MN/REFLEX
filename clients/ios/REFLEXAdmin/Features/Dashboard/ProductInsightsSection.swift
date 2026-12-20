import SwiftUI
import REFLEXCore

/// Product-level insights on the admin dashboard: sales in the last 30 days,
/// stock alerts, and review ratings. Hidden entirely when the backend does
/// not send insights yet.
struct ProductInsightsSection: View {
    let insights: AdminProductInsights

    var body: some View {
        VStack(spacing: Spacing.md) {
            ProductSalesSummaryCard(insights: insights)

            TopProductsView(products: insights.topProducts, windowDays: insights.windowDays)

            ProductStockAlertsCard(insights: insights)

            if !insights.bestRated.isEmpty || !insights.worstRated.isEmpty {
                ProductRatingsCard(insights: insights)
            }
        }
    }
}

// MARK: - Sales Summary

private struct ProductSalesSummaryCard: View {
    let insights: AdminProductInsights

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                Text("БАРААНЫ БОРЛУУЛАЛТ")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .tracking(2)

                Spacer()

                Text("Сүүлийн \(insights.windowDays) хоног")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            HStack(spacing: Spacing.sm) {
                SalesMetricColumn(
                    title: "Орлого",
                    value: insights.revenue.compactTugrik,
                    icon: "tugriksign.circle",
                    color: .adminSuccess
                )
                SalesMetricColumn(
                    title: "Зарагдсан",
                    value: "\(insights.unitsSold) ш",
                    icon: "shippingbox",
                    color: .blue
                )
                SalesMetricColumn(
                    title: "Захиалга",
                    value: "\(insights.paidOrders)",
                    icon: "bag",
                    color: .purple
                )
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

private struct SalesMetricColumn: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(color)

            Text(value)
                .font(.reflexBody(15, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(title)
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminBackground)
        )
    }
}

// MARK: - Stock Alerts

private struct ProductStockAlertsCard: View {
    let insights: AdminProductInsights

    private var hasAlerts: Bool {
        !insights.outOfStock.isEmpty || !insights.lowStock.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("АГУУЛАХЫН СЭРЭМЖЛҮҮЛЭГ")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            if !hasAlerts {
                HStack(spacing: Spacing.sm) {
                    Image(systemName: "checkmark.circle")
                        .foregroundColor(.adminSuccess)
                    Text("Бүх идэвхтэй барааны үлдэгдэл хангалттай байна")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                }
                .padding(.vertical, Spacing.sm)
            }

            if !insights.outOfStock.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    AdminSectionLabel(title: "ДУУССАН БАРАА")

                    ForEach(insights.outOfStock) { product in
                        StockAlertRow(product: product, badgeText: "Дууссан", badgeColor: .adminRed)
                    }
                }
            }

            if !insights.lowStock.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    AdminSectionLabel(title: "ДУУСАЖ БУЙ БАРАА")

                    ForEach(insights.lowStock) { product in
                        StockAlertRow(
                            product: product,
                            badgeText: "Үлдсэн: \(product.totalStock)",
                            badgeColor: .adminAmber
                        )
                    }
                }
            }

            if insights.staleProductCount > 0 {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Divider()

                    Text("Сүүлийн \(insights.windowDays) хоногт зарагдаагүй идэвхтэй бараа: \(insights.staleProductCount)")
                        .font(.reflexBody(13, weight: .medium))
                        .foregroundColor(.adminTextPrimary)

                    if !insights.staleProducts.isEmpty {
                        Text(insights.staleProducts.map(\.name).joined(separator: ", "))
                            .font(.reflexBody(12))
                            .foregroundColor(.adminTextSecondary)
                            .lineLimit(2)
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

private struct StockAlertRow: View {
    let product: AdminProductStockInsight
    let badgeText: String
    let badgeColor: Color

    var body: some View {
        HStack(spacing: Spacing.sm) {
            ProductThumbnail(imageURL: product.imageUrl, width: 32, height: 40, iconSize: 12)

            VStack(alignment: .leading, spacing: 2) {
                Text(product.name)
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
                    .lineLimit(1)

                if !product.outOfStockSizes.isEmpty && product.totalStock > 0 {
                    Text("Дууссан размер: \(product.outOfStockSizes.joined(separator: ", "))")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            AdminTagBadge(text: badgeText, color: badgeColor)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Ratings

private struct ProductRatingsCard: View {
    let insights: AdminProductInsights

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("БАРААНЫ ҮНЭЛГЭЭ")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            if !insights.bestRated.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    AdminSectionLabel(title: "ҮНЭЛГЭЭ ӨНДӨР")

                    ForEach(insights.bestRated) { rating in
                        RatingRow(rating: rating, starColor: .adminAmber)
                    }
                }
            }

            if !insights.worstRated.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    AdminSectionLabel(title: "АНХААРАХ БАРАА")

                    ForEach(insights.worstRated) { rating in
                        RatingRow(rating: rating, starColor: .adminRed)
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

private struct RatingRow: View {
    let rating: AdminProductRatingInsight
    let starColor: Color

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "star.fill")
                .font(.reflexBody(12))
                .foregroundColor(starColor)

            Text(rating.name)
                .font(.reflexBody(13, weight: .medium))
                .foregroundColor(.adminTextPrimary)
                .lineLimit(1)

            Spacer()

            Text(String(format: "%.1f", rating.averageRating))
                .font(.reflexBody(13, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            Text("(\(rating.reviewCount))")
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(.vertical, 2)
    }
}
