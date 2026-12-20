package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.domain.model.CartItem

interface CartRepository {
    val cartItems: Flow<List<CartItem>>
    val cartItemCount: Flow<Int>
    suspend fun addItem(item: CartItem)
    suspend fun removeItem(itemId: String)
    suspend fun updateQuantity(itemId: String, quantity: Int)
    suspend fun clearCart()
    suspend fun mergeItems(productId: String, size: String): CartItem?
    suspend fun retainValidCartItems(validProductIds: Set<String>)
}
