package mn.reflex.core.data.local

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import javax.inject.Inject
import javax.inject.Singleton

private val Context.favoritesDataStore: DataStore<Preferences> by preferencesDataStore(name = "favorites")

@Singleton
class FavoritesDataStore @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val FAVORITES_KEY = stringSetPreferencesKey("favorite_ids")

    val favoriteIds: Flow<Set<String>> = context.favoritesDataStore.data.map { prefs ->
        FavoriteIdsSanitizer.normalize(prefs[FAVORITES_KEY] ?: emptySet())
    }

    suspend fun toggleFavorite(productId: String) {
        val normalizedProductId = productId.trim()
        if (normalizedProductId.isEmpty()) return

        context.favoritesDataStore.edit { prefs ->
            val current = FavoriteIdsSanitizer.normalize(prefs[FAVORITES_KEY] ?: emptySet()).toMutableSet()
            if (current.contains(normalizedProductId)) {
                current.remove(normalizedProductId)
            } else {
                current.add(normalizedProductId)
            }
            prefs[FAVORITES_KEY] = current
        }
    }

    suspend fun retainValidIds(validIds: Set<String>) {
        val normalizedValidIds = FavoriteIdsSanitizer.normalize(validIds)
        if (normalizedValidIds.isEmpty()) return

        context.favoritesDataStore.edit { prefs ->
            val updated = FavoriteIdsSanitizer.retainValidIds(
                currentIds = prefs[FAVORITES_KEY] ?: emptySet(),
                validIds = normalizedValidIds
            )
            if (updated.isEmpty()) {
                prefs.remove(FAVORITES_KEY)
            } else {
                prefs[FAVORITES_KEY] = updated
            }
        }
    }

    suspend fun clear() {
        context.favoritesDataStore.edit { it.remove(FAVORITES_KEY) }
    }
}
