import Foundation
import Observation
import REFLEXCore

enum ReviewFilter: String, CaseIterable {
    case pending = "Хүлээгдэж буй"
    case approved = "Зөвшөөрсөн"
    case rejected = "Татгалзсан"
    case all = "Бүгд"

    var backendStatus: String? {
        switch self {
        case .pending: return "pending"
        case .approved: return "approved"
        case .rejected: return "rejected"
        case .all: return nil
        }
    }
}

@MainActor
@Observable
final class ReviewListStore {
    private let feedbackService: AdminFeedbackServicing
    private var hasLoaded = false

    var selectedFilter: ReviewFilter = .pending
    var state: LoadState<[AdminReviewRecord]> = .idle
    var reloadErrorMessage: String?

    init(feedbackService: AdminFeedbackServicing? = nil) {
        self.feedbackService = feedbackService ?? LiveAdminFeedbackService()
    }

    var reviews: [AdminReviewRecord] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousReviews = reviews
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            let loaded = try await feedbackService.fetchReviews(status: selectedFilter.backendStatus, limit: 50)
            state = .loaded(loaded)
            // Feed the menu hint from data we already have.
            if selectedFilter == .pending || selectedFilter == .all {
                AdminMenuHints.shared.pendingReviewCount = loaded.filter { $0.status == "pending" }.count
            }
        } catch {
            if hadLoadedContent {
                state = .loaded(previousReviews)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func updateReviewStatus(review: AdminReviewRecord, to newStatus: String) async -> Bool {
        let previousState = state
        let previousReviews = reviews
        do {
            let updatedReview = try await feedbackService.moderateReview(reviewId: review.id, status: newStatus)
            let updatedReviews = previousReviews.map { $0.id == review.id ? updatedReview : $0 }
            state = .loaded(applySelectedFilter(to: updatedReviews))
            return true
        } catch {
            state = previousState
            return false
        }
    }

    private func applySelectedFilter(to reviews: [AdminReviewRecord]) -> [AdminReviewRecord] {
        guard let status = selectedFilter.backendStatus else { return reviews }
        return reviews.filter { $0.status == status }
    }
}
