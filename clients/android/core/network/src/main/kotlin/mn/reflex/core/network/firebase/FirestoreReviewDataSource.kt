package mn.reflex.core.network.firebase

import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Query
import kotlinx.coroutines.tasks.await
import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ReviewStats
import mn.reflex.core.domain.model.ReviewStatus
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FirestoreReviewDataSource @Inject constructor(
    private val firestore: FirebaseFirestore
) {
    suspend fun fetchProductReviews(productId: String, limit: Int = 20): List<ProductReview> {
        val snapshot = firestore.collection("reviews")
            .whereEqualTo("productId", productId)
            .whereEqualTo("status", ReviewStatus.APPROVED.name.lowercase())
            .orderBy("createdAt", Query.Direction.DESCENDING)
            .limit(limit.toLong())
            .get()
            .await()

        return snapshot.documents.mapNotNull { doc ->
            parseReview(doc.id, doc.data ?: emptyMap<String, Any?>())
        }
    }

    suspend fun fetchReviewStats(productId: String): ReviewStats {
        val reviews = fetchProductReviews(productId = productId, limit = 100)
        if (reviews.isEmpty()) return ReviewStats.Empty

        val totalReviews = reviews.size
        val averageRating = reviews.map { it.rating }.average()
        val distribution = mutableMapOf(1 to 0, 2 to 0, 3 to 0, 4 to 0, 5 to 0)
        reviews.forEach { review ->
            distribution[review.rating] = (distribution[review.rating] ?: 0) + 1
        }

        return ReviewStats(
            totalReviews = totalReviews,
            averageRating = averageRating,
            ratingDistribution = distribution
        )
    }

    suspend fun hasUserReviewed(productId: String, userId: String): Boolean {
        val snapshot = firestore.collection("reviews")
            .whereEqualTo("productId", productId)
            .whereEqualTo("userId", userId)
            .limit(1)
            .get()
            .await()

        return !snapshot.isEmpty
    }

    suspend fun hasUserPurchased(productId: String, userId: String): Boolean {
        val snapshot = firestore.collection("orders")
            .whereEqualTo("userId", userId)
            .whereEqualTo("status", "delivered")
            .get()
            .await()

        for (doc in snapshot.documents) {
            val items = SchemaCompat.mapList(doc.data ?: emptyMap<String, Any?>(), "items")
            for (item in items) {
                val itemProductId = SchemaCompat.string(item, "productId")
                if (itemProductId == productId) {
                    return true
                }
            }
        }

        return false
    }

    private fun parseReview(id: String, data: Map<String, Any?>): ProductReview? {
        val productId = SchemaCompat.string(data, "productId") ?: return null
        val userId = SchemaCompat.string(data, "userId") ?: return null
        val userName = SchemaCompat.string(data, "userName") ?: return null
        val rating = SchemaCompat.long(data, "rating")?.toInt()?.coerceIn(1, 5) ?: return null
        val status = parseStatus(SchemaCompat.string(data, "status"))

        return ProductReview(
            id = SchemaCompat.string(data, "id") ?: id,
            productId = productId,
            userId = userId,
            userName = userName,
            rating = rating,
            title = data["title"] as? String,
            comment = data["comment"] as? String,
            createdAt = SchemaCompat.epochMillis(data, "createdAt"),
            isVerifiedPurchase = SchemaCompat.boolean(data, default = false, "isVerifiedPurchase"),
            status = status
        )
    }

    private fun parseStatus(raw: String?): ReviewStatus {
        return when (raw?.lowercase()) {
            "approved" -> ReviewStatus.APPROVED
            "rejected" -> ReviewStatus.REJECTED
            else -> ReviewStatus.PENDING
        }
    }
}
