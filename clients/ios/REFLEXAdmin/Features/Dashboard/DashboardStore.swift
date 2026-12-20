import Foundation
import Observation
import SwiftUI
import REFLEXCore

struct DashboardSnapshot {
    let overview: AdminDashboardOverview
}

@MainActor
@Observable
final class DashboardStore {
    private let dashboardService: AdminDashboardServicing
    private var hasLoaded = false

    var state: LoadState<DashboardSnapshot> = .idle
    var reloadErrorMessage: String?

    init(dashboardService: AdminDashboardServicing? = nil) {
        self.dashboardService = dashboardService ?? LiveAdminDashboardService()
    }

    var snapshot: DashboardSnapshot? {
        state.value
    }

    var adminStats: [AdminStat] {
        guard let overview = snapshot?.overview else { return [] }

        return [
            AdminStat(
                title: "Төлөгдсөн орлого",
                value: formatCurrency(overview.revenue.paid),
                icon: "tugriksign.circle",
                color: .adminSuccess
            ),
            AdminStat(
                title: "Нийт захиалга",
                value: "\(overview.totalOrders)",
                icon: "bag",
                color: .blue
            ),
            AdminStat(
                title: "Хүлээгдэж буй",
                value: "\(overview.pendingOrders)",
                icon: "clock",
                color: .adminAmber
            ),
            AdminStat(
                title: "Идэвхтэй бараа",
                value: "\(overview.activeProducts)",
                icon: "tshirt",
                color: .purple
            ),
        ]
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousSnapshot = snapshot
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }

        do {
            let overview = try await dashboardService.fetchDashboardOverview()
            state = .loaded(DashboardSnapshot(overview: overview))
            // Feed the menu hint from data we already have.
            AdminMenuHints.shared.paidRevenueLabel = formatCurrency(overview.revenue.paid)
        } catch {
            if let previousSnapshot, hadLoadedContent {
                state = .loaded(previousSnapshot)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func formatCurrency(_ value: Double) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM₮", value / 1_000_000)
        } else if value >= 1_000 {
            return String(format: "%.0fK₮", value / 1_000)
        }
        return "\(Int(value))₮"
    }
}

struct FeedbackSummaryItem: Identifiable, Equatable {
    let id: String
    let type: String
    let message: String
    let npsRating: Int?
    let createdAt: Date

    var typeIcon: String {
        switch type {
        case "bug": return "ladybug"
        case "feature_request": return "lightbulb"
        default: return "bubble.left"
        }
    }

    var typeColor: Color {
        switch type {
        case "bug": return .adminRed
        case "feature_request": return .purple
        default: return .blue
        }
    }
}

struct FeedbackSummarySnapshot: Equatable {
    let npsScore: Int
    let totalResponses: Int
    let averageRating: String
    let totalReviews: Int
    let pendingReviews: Int
    let recentFeedback: [FeedbackSummaryItem]
}

@MainActor
@Observable
final class FeedbackSummaryStore {
    private let feedbackService: AdminFeedbackServicing
    private var hasLoaded = false

    var state: LoadState<FeedbackSummarySnapshot> = .idle
    var reloadErrorMessage: String?

    init(feedbackService: AdminFeedbackServicing? = nil) {
        self.feedbackService = feedbackService ?? LiveAdminFeedbackService()
    }

    var snapshot: FeedbackSummarySnapshot? {
        state.value
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousSnapshot = snapshot
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }

        do {
            async let feedbackTask = feedbackService.fetchFeedback(type: nil, userId: nil, limit: 100)
            async let approvedReviewsTask = feedbackService.fetchReviews(status: "approved", limit: 100)
            async let pendingReviewsTask = feedbackService.fetchReviews(status: "pending", limit: 100)

            let (feedback, approvedReviews, pendingReviews) = try await (
                feedbackTask,
                approvedReviewsTask,
                pendingReviewsTask
            )

            let averageRating = approvedReviews.isEmpty
                ? 0.0
                : Double(approvedReviews.map(\.rating).reduce(0, +)) / Double(approvedReviews.count)

            state = .loaded(
                FeedbackSummarySnapshot(
                    npsScore: feedback.summary.npsScore,
                    totalResponses: feedback.summary.npsResponses,
                    averageRating: String(format: "%.1f", averageRating),
                    totalReviews: approvedReviews.count,
                    pendingReviews: pendingReviews.count,
                    recentFeedback: feedback.items.map {
                        FeedbackSummaryItem(
                            id: $0.id,
                            type: $0.type,
                            message: $0.message,
                            npsRating: $0.npsRating,
                            createdAt: $0.createdAt
                        )
                    }
                )
            )
        } catch {
            if let previousSnapshot, hadLoadedContent {
                state = .loaded(previousSnapshot)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
