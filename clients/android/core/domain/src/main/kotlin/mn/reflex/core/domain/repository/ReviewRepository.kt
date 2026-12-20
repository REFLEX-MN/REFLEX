package mn.reflex.core.domain.repository

import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ReviewStats

interface ReviewRepository {
    suspend fun fetchProductReviews(productId: String, limit: Int = 20): List<ProductReview>
    suspend fun fetchReviewStats(productId: String): ReviewStats
    suspend fun hasUserReviewed(productId: String, userId: String): Boolean
    suspend fun hasUserPurchased(productId: String, userId: String): Boolean
    suspend fun submitProductReview(
        productId: String,
        userId: String,
        userName: String,
        rating: Int,
        title: String?,
        comment: String?,
        isVerifiedPurchase: Boolean
    ): ProductReview
}
