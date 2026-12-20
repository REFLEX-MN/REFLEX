package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow

interface RecentlyViewedRepository {
    val recentlyViewedIds: Flow<List<String>>
    suspend fun addProductId(productId: String)
    suspend fun retainValidRecentlyViewed(validProductIds: Set<String>)
    suspend fun clearRecentlyViewed()
}
