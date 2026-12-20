import SwiftUI
import REFLEXCore

// MARK: - Top Products View
struct TopProductsView: View {
    let products: [AdminProductSalesInsight]
    var windowDays: Int = 30

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            // Header
            HStack {
                Text("ШИЛДЭГ БҮТЭЭГДЭХҮҮН")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .tracking(2)

                Spacer()

                Text("Сүүлийн \(windowDays) хоног")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            if products.isEmpty {
                VStack(spacing: Spacing.sm) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(.adminTextSecondary)

                    Text("Сүүлийн \(windowDays) хоногт борлуулалт бүртгэгдээгүй байна")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.lg)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(products.enumerated()), id: \.element.id) { index, product in
                        TopProductRow(rank: index + 1, product: product)

                        if index < products.count - 1 {
                            Divider()
                                .padding(.leading, 48)
                        }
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

// MARK: - Top Product Row
/// Product thumbnail with the shared t-shirt placeholder for missing images,
/// used by the dashboard's sales and stock rows.
struct ProductThumbnail: View {
    let imageURL: String?
    var width: CGFloat = 40
    var height: CGFloat = 50
    var iconSize: CGFloat = 16

    var body: some View {
        if let imageURL {
            CachedImage(urlString: imageURL)
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))
        } else {
            RoundedRectangle(cornerRadius: CornerRadius.small)
                .fill(Color.adminHairline)
                .frame(width: width, height: height)
                .overlay {
                    Image(systemName: "tshirt")
                        .font(.system(size: iconSize))
                        .foregroundColor(.adminTextSecondary)
                }
        }
    }
}

struct TopProductRow: View {
    let rank: Int
    let product: AdminProductSalesInsight

    var body: some View {
        HStack(spacing: Spacing.sm) {
            // Rank
            Text("\(rank)")
                .font(.reflexBody(14, weight: .bold))
                .foregroundColor(rankColor)
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(rankColor.opacity(0.15))
                )

            ProductThumbnail(imageURL: product.imageUrl, width: 40, height: 50, iconSize: 16)

            // Info
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name)
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
                    .lineLimit(1)

                Text("\(product.quantitySold) ширхэг")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()

            // Revenue
            Text(Decimal(product.revenue).formattedAsMoney)
                .font(.reflexBody(13, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
        }
        .padding(.vertical, Spacing.xs)
    }

    private var rankColor: Color {
        switch rank {
        case 1: return .adminAmber
        case 2: return .adminTextSecondary
        case 3: return .adminAmber
        default: return .adminTextSecondary
        }
    }
}
