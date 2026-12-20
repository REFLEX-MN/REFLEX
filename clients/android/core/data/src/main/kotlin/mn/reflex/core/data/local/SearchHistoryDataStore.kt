package mn.reflex.core.data.local

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import mn.reflex.core.common.Constants
import javax.inject.Inject
import javax.inject.Singleton

private val Context.searchDataStore: DataStore<Preferences> by preferencesDataStore(name = "search_history")

@Singleton
class SearchHistoryDataStore @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val HISTORY_KEY = stringPreferencesKey("search_history")

    val searchHistory: Flow<List<String>> = context.searchDataStore.data.map { prefs ->
        val raw = prefs[HISTORY_KEY] ?: return@map emptyList()
        try {
            SearchHistorySanitizer.normalize(
                json.decodeFromString<List<String>>(raw),
                Constants.MAX_SEARCH_HISTORY
            )
        } catch (_: Exception) {
            emptyList()
        }
    }

    suspend fun addQuery(query: String) {
        context.searchDataStore.edit { prefs ->
            val current = try {
                json.decodeFromString<List<String>>(prefs[HISTORY_KEY] ?: "[]")
            } catch (_: Exception) { emptyList() }
            val updated = SearchHistorySanitizer.add(
                current,
                query,
                Constants.MAX_SEARCH_HISTORY
            )
            prefs[HISTORY_KEY] = json.encodeToString(updated)
        }
    }

    suspend fun removeQuery(query: String) {
        context.searchDataStore.edit { prefs ->
            val current = try {
                json.decodeFromString<List<String>>(prefs[HISTORY_KEY] ?: "[]")
            } catch (_: Exception) { emptyList() }
            prefs[HISTORY_KEY] = json.encodeToString(
                SearchHistorySanitizer.remove(
                    current,
                    query,
                    Constants.MAX_SEARCH_HISTORY
                )
            )
        }
    }

    suspend fun clear() {
        context.searchDataStore.edit { it.remove(HISTORY_KEY) }
    }
}
