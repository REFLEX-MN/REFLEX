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

private val Context.recentlyViewedDataStore: DataStore<Preferences> by preferencesDataStore(name = "recently_viewed")

@Singleton
class RecentlyViewedDataStore @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val KEY = stringPreferencesKey("recently_viewed_ids")

    val recentlyViewedIds: Flow<List<String>> = context.recentlyViewedDataStore.data.map { prefs ->
        val raw = prefs[KEY] ?: return@map emptyList()
        decodeIds(raw)
    }

    suspend fun addProductId(productId: String) {
        context.recentlyViewedDataStore.edit { prefs ->
            val updated = RecentlyViewedIdsSanitizer.add(
                ids = decodeIds(prefs[KEY] ?: "[]"),
                productId = productId,
                maxItems = Constants.MAX_RECENTLY_VIEWED
            )
            if (updated.isEmpty()) {
                prefs.remove(KEY)
            } else {
                prefs[KEY] = json.encodeToString(updated)
            }
        }
    }

    suspend fun retainValidProductIds(validProductIds: Set<String>) {
        val normalizedValidIds = validProductIds.map { it.trim() }.filter { it.isNotEmpty() }.toSet()
        if (normalizedValidIds.isEmpty()) return

        context.recentlyViewedDataStore.edit { prefs ->
            val updated = RecentlyViewedIdsSanitizer.retainValidIds(
                ids = decodeIds(prefs[KEY] ?: "[]"),
                validProductIds = normalizedValidIds,
                maxItems = Constants.MAX_RECENTLY_VIEWED
            )
            if (updated.isEmpty()) {
                prefs.remove(KEY)
            } else {
                prefs[KEY] = json.encodeToString(updated)
            }
        }
    }

    suspend fun clear() {
        context.recentlyViewedDataStore.edit { it.remove(KEY) }
    }

    private fun decodeIds(raw: String): List<String> =
        try {
            RecentlyViewedIdsSanitizer.normalize(
                json.decodeFromString<List<String>>(raw),
                Constants.MAX_RECENTLY_VIEWED
            )
        } catch (_: Exception) {
            emptyList()
        }
}
