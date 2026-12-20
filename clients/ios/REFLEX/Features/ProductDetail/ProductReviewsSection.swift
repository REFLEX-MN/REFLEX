import SwiftUI
import REFLEXCore

// MARK: - Product Reviews Section

/// Section to display product reviews on ProductDetailView
struct ProductReviewsSection: View {
    let productId: String
    var showsHeader: Bool = true
    var onSummaryChanged: ((String) -> Void)? = nil
    @Environment(AppState.self) private var appState

    @State private var reviews: [ProductReview] = []
    @State private var stats: ReviewStats = .empty
    @State private var isLoading = true
    @State private var showWriteReview = false
    @State private var hasReviewed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if showsHeader {
                // Header
                HStack {
                    Text("ҮНЭЛГЭЭ & СЭТГЭГДЭЛ")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.textSecondary)
                        .tracking(2)

                    Spacer()

                    if appState.isAuthenticated && !hasReviewed {
                        Button {
                            showWriteReview = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 12))
                                Text("Сэтгэгдэл бичих")
                                    .font(.reflexBody(12, weight: .medium))
                            }
                            .foregroundColor(.accent)
                        }
                    }
                }
            }

            if !showsHeader && appState.isAuthenticated && !hasReviewed {
                HStack {
                    Spacer()
                    Button {
                        showWriteReview = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 12))
                            Text("Сэтгэгдэл бичих")
                                .font(.reflexBody(12, weight: .medium))
                        }
                        .foregroundColor(.accent)
                    }
                }
            }

            if isLoading {
                ReviewsSkeleton()
            } else if stats.totalReviews == 0 {
                NoReviewsView(onWriteReview: {
                    if appState.isAuthenticated {
                        showWriteReview = true
                    }
                }, isAuthenticated: appState.isAuthenticated)
            } else {
                // Rating Summary
                RatingSummaryCard(stats: stats)

                // Reviews List: flat rows split by hairlines (no card chrome)
                VStack(alignment: .leading, spacing: Spacing.md) {
                    ForEach(Array(reviews.prefix(3).enumerated()), id: \.element.id) { index, review in
                        if index > 0 {
                            Divider()
                        }
                        ReviewCard(review: review)
                    }

                    if reviews.count > 3 {
                        Button {
                            // Could navigate to full reviews list
                        } label: {
                            Text("Бүх сэтгэгдэл үзэх (\(reviews.count))")
                                .font(.reflexBody(13, weight: .medium))
                                .foregroundColor(.accent)
                        }
                        .padding(.top, Spacing.xs)
                    }
                }
            }
        }
        .task {
            await loadReviews()
        }
        .sheet(isPresented: $showWriteReview) {
            WriteReviewSheet(productId: productId) { _ in
                Task {
                    await loadReviews()
                    hasReviewed = true
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func loadReviews() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let userId = appState.currentUser?.id
            async let reviewsTask = FeedbackService.shared.fetchProductReviews(productId: productId, limit: 100)
            async let reviewedTask = loadHasReviewed(userId: userId)

            let (fetchedReviews, reviewed) = try await (reviewsTask, reviewedTask)
            let fetchedStats = FeedbackService.shared.reviewStats(from: fetchedReviews)

            await MainActor.run {
                reviews = Array(fetchedReviews.prefix(20))
                stats = fetchedStats
                hasReviewed = reviewed
                onSummaryChanged?(reviewSummary(for: fetchedStats))
            }
        } catch {
            await MainActor.run {
                onSummaryChanged?("Үнэлгээ, сэтгэгдэл харах")
            }
        }
    }

    private func loadHasReviewed(userId: String?) async -> Bool {
        guard let userId else { return false }
        do {
            return try await FeedbackService.shared.hasUserReviewed(
                productId: productId,
                userId: userId
            )
        } catch {
            return false
        }
    }

    private func reviewSummary(for stats: ReviewStats) -> String {
        guard stats.totalReviews > 0 else {
            return "Үнэлгээ, сэтгэгдэл харах"
        }
        return "\(stats.formattedAverageRating) ★ · \(stats.totalReviews) сэтгэгдэл"
    }
}

// MARK: - Rating Summary Card

struct RatingSummaryCard: View {
    let stats: ReviewStats

    var body: some View {
        HStack(spacing: Spacing.lg) {
            // Average rating
            VStack(spacing: Spacing.xxs) {
                Text(stats.formattedAverageRating)
                    .font(.reflexDisplay(36, weight: .bold))
                    .foregroundColor(.textPrimary)

                StarRating(rating: Int(stats.averageRating.rounded()))

                Text("\(stats.totalReviews) сэтгэгдэл")
                    .font(.reflexBody(12))
                    .foregroundColor(.textSecondary)
            }

            // Rating bars
            VStack(alignment: .leading, spacing: 4) {
                ForEach((1...5).reversed(), id: \.self) { star in
                    RatingBar(
                        star: star,
                        count: stats.ratingDistribution[star] ?? 0,
                        total: stats.totalReviews
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
        // Flat on the black background (locked v2: no card chrome).
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Rating Bar

struct RatingBar: View {
    let star: Int
    let count: Int
    let total: Int

    private var percentage: CGFloat {
        total > 0 ? CGFloat(count) / CGFloat(total) : 0
    }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Text("\(star)")
                .font(.reflexBody(12))
                .foregroundColor(.textSecondary)
                .frame(width: 12, alignment: .trailing)

            Image(systemName: "star.fill")
                .font(.system(size: 10))
                .foregroundColor(.textSecondary)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.reflexLightGray)
                        .frame(height: 6)

                    Rectangle()
                        .fill(Color.textPrimary)
                        .frame(width: geometry.size.width * percentage, height: 6)
                }
            }
            .frame(height: 6)

            Text("\(count)")
                .font(.reflexBody(11))
                .foregroundColor(.textSecondary)
                .frame(width: 24, alignment: .leading)
        }
    }
}

// MARK: - Star Rating

struct StarRating: View {
    let rating: Int
    var size: CGFloat = 14
    // Locked palette: stars are primary ink, never yellow (red stays
    // reserved for sale badges / alert chips / saved hearts).
    var color: Color = .textPrimary

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: index <= rating ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundColor(index <= rating ? color : .reflexGray)
            }
        }
    }
}

// MARK: - Review Card

struct ReviewCard: View {
    let review: ProductReview

    private var formattedDate: String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: review.createdAt)
        return String(
            format: "%04d.%02d.%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                // User avatar
                ZStack {
                    Circle()
                        .fill(Color.textPrimary.opacity(0.08))
                        .frame(width: 36, height: 36)

                    Text(String(review.userName.prefix(1)))
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(.textPrimary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Spacing.xs) {
                        Text(review.userName)
                            .font(.reflexBody(14, weight: .medium))
                            .foregroundColor(.textPrimary)

                        if review.isVerifiedPurchase {
                            // Monochrome status (locked v2: no green/colored pills)
                            HStack(spacing: 2) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 10))
                                Text("Баталгаажсан")
                                    .font(.reflexBody(10, weight: .medium))
                            }
                            .foregroundColor(.textSecondary)
                        }
                    }

                    HStack(spacing: Spacing.xs) {
                        StarRating(rating: review.rating, size: 10)
                        Text(formattedDate)
                            .font(.reflexBody(11))
                            .foregroundColor(.textSecondary)
                    }
                }

                Spacer()
            }

            if let title = review.title {
                Text(title)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.textPrimary)
            }

            if let comment = review.comment {
                Text(comment)
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
            }
        }
        // Flat row (locked v2: no rounded card chrome).
    }
}

// MARK: - No Reviews View

struct NoReviewsView: View {
    let onWriteReview: () -> Void
    let isAuthenticated: Bool

    var body: some View {
        VStack(spacing: Spacing.sm) {
            Image(systemName: "star.bubble")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.reflexGray)

            Text("Сэтгэгдэл байхгүй байна")
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.textPrimary)

            if isAuthenticated {
                Button(action: onWriteReview) {
                    Text("Эхний сэтгэгдэл бичих")
                        .font(.reflexBody(13, weight: .medium))
                        .foregroundColor(.accent)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.lg)
    }
}

// MARK: - Reviews Skeleton

struct ReviewsSkeleton: View {
    var body: some View {
        VStack(spacing: Spacing.sm) {
            HStack(spacing: Spacing.lg) {
                VStack {
                    SkeletonView()
                        .frame(width: 60, height: 40)
                    SkeletonView()
                        .frame(width: 80, height: 14)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<5, id: \.self) { _ in
                        SkeletonView()
                            .frame(height: 6)
                    }
                }
            }
            .padding(.vertical, Spacing.xs)
        }
    }
}
