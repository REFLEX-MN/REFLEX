package mn.reflex.core.domain.model

data class ProductReview(
    val id: String,
    val productId: String,
    val userId: String,
    val userName: String,
    val rating: Int,
    val title: String? = null,
    val comment: String? = null,
    val createdAt: Long = System.currentTimeMillis(),
    val isVerifiedPurchase: Boolean = false,
    val status: ReviewStatus = ReviewStatus.PENDING
)

enum class ReviewStatus {
    PENDING,
    APPROVED,
    REJECTED
}

data class ReviewStats(
    val totalReviews: Int,
    val averageRating: Double,
    val ratingDistribution: Map<Int, Int>
) {
    companion object {
        val Empty = ReviewStats(
            totalReviews = 0,
            averageRating = 0.0,
            ratingDistribution = mapOf(1 to 0, 2 to 0, 3 to 0, 4 to 0, 5 to 0)
        )
    }
}
