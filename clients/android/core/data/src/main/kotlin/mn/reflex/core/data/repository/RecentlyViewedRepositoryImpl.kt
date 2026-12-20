package mn.reflex.core.data.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.data.local.RecentlyViewedDataStore
import mn.reflex.core.domain.repository.RecentlyViewedRepository
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class RecentlyViewedRepositoryImpl @Inject constructor(
    private val recentlyViewedDataStore: RecentlyViewedDataStore
) : RecentlyViewedRepository {

    override val recentlyViewedIds: Flow<List<String>> = recentlyViewedDataStore.recentlyViewedIds

    override suspend fun addProductId(productId: String) = recentlyViewedDataStore.addProductId(productId)

    override suspend fun retainValidRecentlyViewed(validProductIds: Set<String>) =
        recentlyViewedDataStore.retainValidProductIds(validProductIds)

    override suspend fun clearRecentlyViewed() = recentlyViewedDataStore.clear()
}
