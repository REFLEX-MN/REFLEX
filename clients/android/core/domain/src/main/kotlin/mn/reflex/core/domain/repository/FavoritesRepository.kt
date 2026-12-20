package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow

interface FavoritesRepository {
    val favoriteIds: Flow<Set<String>>
    suspend fun toggleFavorite(productId: String)
    suspend fun isFavorite(productId: String): Boolean
    suspend fun retainValidFavorites(validProductIds: Set<String>)
    suspend fun clearFavorites()
}
