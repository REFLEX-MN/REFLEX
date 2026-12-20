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
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.ProductSize
import javax.inject.Inject
import javax.inject.Singleton

private val Context.cartDataStore: DataStore<Preferences> by preferencesDataStore(name = "cart")

@Serializable
private data class CartItemDto(
    val id: String,
    val productId: String,
    val productName: String,
    val productImageUrl: String?,
    val size: String,
    val color: String? = null,
    val unitPrice: Long,
    val originalUnitPrice: Long? = null,
    val preorder: mn.reflex.core.domain.model.ProductPreorder? = null,
    val quantity: Int,
    val addedAt: Long
)

@Singleton
class CartDataStore @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val CART_KEY = stringPreferencesKey("cart_items")

    val cartItems: Flow<List<CartItem>> = context.cartDataStore.data.map { prefs ->
        val raw = prefs[CART_KEY] ?: return@map emptyList()
        decodeCartItems(raw)
    }

    suspend fun saveCartItems(items: List<CartItem>) {
        val normalizedItems = CartItemsSanitizer.normalize(items)
        context.cartDataStore.edit { prefs ->
            if (normalizedItems.isEmpty()) {
                prefs.remove(CART_KEY)
            } else {
                prefs[CART_KEY] = json.encodeToString(normalizedItems.map { it.toDto() })
            }
        }
    }

    suspend fun retainValidProductIds(validProductIds: Set<String>) {
        val normalizedValidIds = validProductIds.map { it.trim() }.filter { it.isNotEmpty() }.toSet()
        if (normalizedValidIds.isEmpty()) return

        context.cartDataStore.edit { prefs ->
            val current = decodeCartItems(prefs[CART_KEY] ?: "[]")
            val updated = CartItemsSanitizer.retainValidProducts(current, normalizedValidIds)
            if (updated.isEmpty()) {
                prefs.remove(CART_KEY)
            } else {
                prefs[CART_KEY] = json.encodeToString(updated.map { it.toDto() })
            }
        }
    }

    private fun decodeCartItems(raw: String): List<CartItem> =
        try {
            CartItemsSanitizer.normalize(json.decodeFromString<List<CartItemDto>>(raw).mapNotNull { it.toDomain() })
        } catch (_: Exception) {
            emptyList()
        }

    private fun CartItemDto.toDomain(): CartItem? {
        val productSize = ProductSize.fromRaw(size) ?: return null
        return CartItem(
        id = id, productId = productId, productName = productName,
        productImageUrl = productImageUrl,
        size = productSize,
        color = color,
        unitPrice = unitPrice,
        originalUnitPrice = originalUnitPrice,
        preorder = preorder,
        quantity = quantity,
        addedAt = addedAt
        )
    }

    private fun CartItem.toDto() = CartItemDto(
        id = id, productId = productId, productName = productName,
        productImageUrl = productImageUrl, size = size.rawValue,
        color = color,
        unitPrice = unitPrice,
        originalUnitPrice = originalUnitPrice,
        preorder = preorder,
        quantity = quantity,
        addedAt = addedAt
    )
}
