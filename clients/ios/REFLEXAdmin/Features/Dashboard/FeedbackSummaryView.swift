import SwiftUI
import REFLEXCore

struct FeedbackSummaryView: View {
    @State private var store = FeedbackSummaryStore()

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                Text("САНАЛ ХҮСЭЛТ")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .tracking(2)

                Spacer()

                NavigationLink(destination: AdminFeedbackInboxView()) {
                    Text("Бүгдийг үзэх →")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminRed)
                }
            }

            if store.state.isLoading {
                HStack {
                    SkeletonView()
                        .frame(width: 100, height: 80)
                    Spacer()
                    SkeletonView()
                        .frame(width: 100, height: 80)
                }
                .padding(Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            } else if let loadError = store.state.errorMessage {
                VStack(spacing: Spacing.sm) {
                    Text("Санал хүсэлт ачаалагдсангүй")
                        .font(.reflexBody(14, weight: .medium))
                        .foregroundColor(.adminTextPrimary)

                    Text(loadError)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                        .multilineTextAlignment(.center)

                    Button("Дахин оролдох") {
                        Task { await store.reload() }
                    }
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminRed)
                }
                .frame(maxWidth: .infinity)
                .padding(Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            } else if let snapshot = store.snapshot {
                content(snapshot: snapshot)
            }
        }
        .task {
            await store.loadIfNeeded()
        }
    }

    @ViewBuilder
    private func content(snapshot: FeedbackSummarySnapshot) -> some View {
        VStack(spacing: Spacing.md) {
            HStack(spacing: Spacing.md) {
                VStack(spacing: Spacing.xxs) {
                    Text("\(snapshot.npsScore)")
                        .font(.reflexDisplay(32, weight: .medium))
                        .foregroundColor(scoreColor(snapshot.npsScore))

                    Text("Үнэлгээний оноо")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)

                    Text("\(snapshot.totalResponses) хариулт")
                        .font(.reflexBody(10))
                        .foregroundColor(.adminTextSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(scoreColor(snapshot.npsScore).opacity(0.1))
                )

                VStack(spacing: Spacing.xxs) {
                    HStack(spacing: 4) {
                        Text(snapshot.averageRating)
                            .font(.reflexDisplay(32, weight: .medium))
                            .foregroundColor(.adminTextPrimary)

                        Image(systemName: "star.fill")
                            .font(.reflexBody(16, weight: .medium))
                            .foregroundColor(.adminAmber)
                    }

                    Text("Дундаж үнэлгээ")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)

                    Text("\(snapshot.totalReviews) сэтгэгдэл")
                        .font(.reflexBody(10))
                        .foregroundColor(.adminTextSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(Color.adminBackground)
                )
            }

            if snapshot.pendingReviews > 0 {
                HStack(spacing: Spacing.sm) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundColor(.adminAmber)

                    Text("\(snapshot.pendingReviews) сэтгэгдэл хүлээгдэж байна")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextPrimary)

                    Spacer()

                    NavigationLink(destination: AdminReviewsView()) {
                        Text("Үзэх")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.adminRed)
                    }
                }
                .padding(Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(Color.adminAmber.opacity(0.1))
                )
            }

            if !snapshot.recentFeedback.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Сүүлийн санал хүсэлт")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminTextSecondary)

                    ForEach(snapshot.recentFeedback.prefix(3)) { feedback in
                        FeedbackItemRow(feedback: feedback)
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

    private func scoreColor(_ score: Int) -> Color {
        if score >= 50 {
            return .adminSuccess
        } else if score >= 0 {
            return .adminAmber
        }
        return .adminRed
    }
}

struct FeedbackItemRow: View {
    let feedback: FeedbackSummaryItem

    private var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: feedback.createdAt, relativeTo: Date())
    }

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: feedback.typeIcon)
                .font(.reflexBody(14))
                .foregroundColor(feedback.typeColor)
                .frame(width: 24)

            Text(feedback.message)
                .font(.reflexBody(12))
                .foregroundColor(.adminTextPrimary)
                .lineLimit(2)

            Spacer()

            Text(formattedDate)
                .font(.reflexBody(10))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(.vertical, Spacing.xxs)
    }
}
