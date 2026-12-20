package mn.reflex.core.data.repository

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import mn.reflex.core.data.local.FavoritesDataStore
import mn.reflex.core.domain.repository.FavoritesRepository
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FavoritesRepositoryImpl @Inject constructor(
    private val favoritesDataStore: FavoritesDataStore
) : FavoritesRepository {

    override val favoriteIds: Flow<Set<String>> = favoritesDataStore.favoriteIds

    override suspend fun toggleFavorite(productId: String) = favoritesDataStore.toggleFavorite(productId)

    override suspend fun isFavorite(productId: String): Boolean =
        favoritesDataStore.favoriteIds.first().contains(productId)

    override suspend fun retainValidFavorites(validProductIds: Set<String>) =
        favoritesDataStore.retainValidIds(validProductIds)

    override suspend fun clearFavorites() = favoritesDataStore.clear()
}
