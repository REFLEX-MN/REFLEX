package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow

interface SearchRepository {
    val searchHistory: Flow<List<String>>
    suspend fun addSearchQuery(query: String)
    suspend fun removeSearchQuery(query: String)
    suspend fun clearSearchHistory()
}
