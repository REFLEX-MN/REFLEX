package mn.reflex.core.data.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.data.local.SearchHistoryDataStore
import mn.reflex.core.domain.repository.SearchRepository
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class SearchRepositoryImpl @Inject constructor(
    private val searchHistoryDataStore: SearchHistoryDataStore
) : SearchRepository {

    override val searchHistory: Flow<List<String>> = searchHistoryDataStore.searchHistory

    override suspend fun addSearchQuery(query: String) = searchHistoryDataStore.addQuery(query)

    override suspend fun removeSearchQuery(query: String) = searchHistoryDataStore.removeQuery(query)

    override suspend fun clearSearchHistory() = searchHistoryDataStore.clear()
}
