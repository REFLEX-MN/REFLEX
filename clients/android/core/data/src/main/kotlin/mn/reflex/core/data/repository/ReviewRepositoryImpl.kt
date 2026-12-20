package mn.reflex.core.data.repository

import mn.reflex.core.data.backend.ReviewApiClient
import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ReviewStats
import mn.reflex.core.domain.repository.ReviewRepository
import mn.reflex.core.network.firebase.FirestoreReviewDataSource
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class ReviewRepositoryImpl @Inject constructor(
    private val reviewDataSource: FirestoreReviewDataSource,
    private val reviewApiClient: ReviewApiClient
) : ReviewRepository {

    override suspend fun fetchProductReviews(productId: String, limit: Int): List<ProductReview> =
        reviewDataSource.fetchProductReviews(productId, limit)

    override suspend fun fetchReviewStats(productId: String): ReviewStats =
        reviewDataSource.fetchReviewStats(productId)

    override suspend fun hasUserReviewed(productId: String, userId: String): Boolean =
        reviewDataSource.hasUserReviewed(productId, userId)

    override suspend fun hasUserPurchased(productId: String, userId: String): Boolean =
        reviewDataSource.hasUserPurchased(productId, userId)

    override suspend fun submitProductReview(
        productId: String,
        userId: String,
        userName: String,
        rating: Int,
        title: String?,
        comment: String?,
        isVerifiedPurchase: Boolean
    ): ProductReview = reviewApiClient.submitProductReview(
        productId = productId,
        userName = userName,
        rating = rating,
        title = title,
        comment = comment
    )
}
