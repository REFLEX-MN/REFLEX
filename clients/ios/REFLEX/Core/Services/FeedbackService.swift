import Foundation
import REFLEXCore
import FirebaseFirestore
import StoreKit
import UIKit

nonisolated private struct ReviewSubmissionRequest: Encodable, Sendable {
    let productId: String
    let userName: String
    let rating: Int
    let title: String?
    let comment: String?
}

nonisolated private struct ReviewResponseDTO: Decodable, Sendable {
    let id: String
    let productId: String
    let userId: String
    let userName: String
    let rating: Int
    let title: String?
    let comment: String?
    let status: ProductReview.ReviewStatus
    let isVerifiedPurchase: Bool
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case productId
        case userId
        case userName
        case rating
        case title
        case comment
        case status
        case isVerifiedPurchase
        case createdAt
    }

    func toProductReview() -> ProductReview {
        ProductReview(
            id: id,
            productId: productId,
            userId: userId,
            userName: userName,
            rating: rating,
            title: title,
            comment: comment,
            createdAt: createdAt,
            isVerifiedPurchase: isVerifiedPurchase,
            status: status
        )
    }
}

/// Service for managing product reviews and app feedback
final class FeedbackService {
    static let shared = FeedbackService()
    private var db: Firestore { FirebaseConfig.db }
    private let apiClient: APIClientProtocol

    private init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    // MARK: - Product Reviews

    /// Submit a product review
    func submitProductReview(
        productId: String,
        userId: String,
        userName: String,
        rating: Int,
        title: String?,
        comment: String?,
        isVerifiedPurchase: Bool = false
    ) async throws -> ProductReview {
        _ = userId
        _ = isVerifiedPurchase

        let review: ReviewResponseDTO = try await apiClient.request(
            "/v1/reviews",
            method: .post,
            body: ReviewSubmissionRequest(
                productId: productId,
                userName: userName,
                rating: rating,
                title: title,
                comment: comment
            ),
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        return review.toProductReview()
    }

    /// Fetch approved reviews for a product
    func fetchProductReviews(productId: String, limit: Int = 20) async throws -> [ProductReview] {
        let snapshot = try await db.collection("reviews")
            .whereField("productId", isEqualTo: productId)
            .whereField("status", isEqualTo: ProductReview.ReviewStatus.approved.rawValue)
            .order(by: "createdAt", descending: true)
            .limit(to: limit)
            .getDocuments()

        return snapshot.documents.compactMap { doc in
            parseReview(from: doc.data())
        }
    }

    /// Fetch review statistics for a product
    func fetchReviewStats(productId: String) async throws -> ReviewStats {
        let reviews = try await fetchProductReviews(productId: productId, limit: 100)
        return reviewStats(from: reviews)
    }

    func reviewStats(from reviews: [ProductReview]) -> ReviewStats {
        guard !reviews.isEmpty else { return .empty }

        let totalReviews = reviews.count
        let averageRating = Double(reviews.reduce(0) { $0 + $1.rating }) / Double(totalReviews)

        var distribution: [Int: Int] = [1: 0, 2: 0, 3: 0, 4: 0, 5: 0]
        for review in reviews {
            distribution[review.rating, default: 0] += 1
        }

        return ReviewStats(
            totalReviews: totalReviews,
            averageRating: averageRating,
            ratingDistribution: distribution
        )
    }

    /// Check if a user has already reviewed a product
    func hasUserReviewed(productId: String, userId: String) async throws -> Bool {
        let snapshot = try await db.collection("reviews")
            .whereField("productId", isEqualTo: productId)
            .whereField("userId", isEqualTo: userId)
            .limit(to: 1)
            .getDocuments()

        return !snapshot.documents.isEmpty
    }

    /// Check if user has purchased this product (for verified purchase badge)
    func hasUserPurchased(productId: String, userId: String) async throws -> Bool {
        let snapshot = try await db.collection("orders")
            .whereField("userId", isEqualTo: userId)
            .whereField("status", isEqualTo: "delivered")
            .getDocuments()

        for doc in snapshot.documents {
            if let items = doc.data()["items"] as? [[String: Any]] {
                for item in items {
                    if let itemProductId = item["productId"] as? String,
                       itemProductId == productId {
                        return true
                    }
                }
            }
        }

        return false
    }

    // MARK: - App Feedback

    /// Submit app feedback
    func submitAppFeedback(
        userId: String,
        type: AppFeedback.FeedbackType,
        message: String,
        npsRating: Int? = nil
    ) async throws {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let deviceInfo = "\(UIDevice.current.model) - iOS \(UIDevice.current.systemVersion)"

        let feedback = AppFeedback(
            userId: userId,
            type: type,
            message: message,
            npsRating: npsRating,
            appVersion: appVersion,
            deviceInfo: deviceInfo
        )

        try await db.collection("feedback")
            .document(feedback.id)
            .setData(feedback.dictionary)
    }

    // MARK: - App Store Review Prompt

    /// Request App Store review (using SKStoreReviewController)
    @MainActor
    func promptForAppStoreReview() {
        if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
        }
    }

    /// Determine if we should prompt for App Store review
    func shouldPromptForReview(orderCount: Int) -> Bool {
        // Prompt after 3rd delivered order
        guard orderCount >= 3 else { return false }

        // Check if already prompted recently (30 days)
        let lastPromptKey = "lastAppStoreReviewPrompt"
        if let lastPrompt = UserDefaults.standard.object(forKey: lastPromptKey) as? Date {
            let daysSinceLastPrompt = Calendar.current.dateComponents([.day], from: lastPrompt, to: Date()).day ?? 0
            if daysSinceLastPrompt < 30 {
                return false
            }
        }

        // Mark as prompted
        UserDefaults.standard.set(Date(), forKey: lastPromptKey)
        return true
    }

    // MARK: - Helpers

    private func parseReview(from data: [String: Any]) -> ProductReview? {
        guard let id = data["id"] as? String,
              let productId = data["productId"] as? String,
              let userId = data["userId"] as? String,
              let userName = data["userName"] as? String,
              let rating = data["rating"] as? Int,
              let createdAt = (data["createdAt"] as? Timestamp)?.dateValue(),
              let statusString = data["status"] as? String,
              let status = ProductReview.ReviewStatus(rawValue: statusString) else {
            return nil
        }

        return ProductReview(
            id: id,
            productId: productId,
            userId: userId,
            userName: userName,
            rating: rating,
            title: data["title"] as? String,
            comment: data["comment"] as? String,
            createdAt: createdAt,
            isVerifiedPurchase: data["isVerifiedPurchase"] as? Bool ?? false,
            status: status
        )
    }
}
