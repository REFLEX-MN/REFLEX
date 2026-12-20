package mn.reflex.core.data.repository

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mn.reflex.core.data.local.CartDataStore
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.repository.CartRepository
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class CartRepositoryImpl @Inject constructor(
    private val cartDataStore: CartDataStore
) : CartRepository {
    private val mutationMutex = Mutex()

    override val cartItems: Flow<List<CartItem>> = cartDataStore.cartItems

    override val cartItemCount: Flow<Int> = cartDataStore.cartItems.map { items ->
        items.sumOf { it.quantity }
    }

    override suspend fun addItem(item: CartItem) = mutationMutex.withLock {
        val current = cartDataStore.cartItems.first().toMutableList()
        val existingIndex = current.indexOfFirst {
            it.productId == item.productId && it.size == item.size && it.color == item.color
        }
        if (existingIndex >= 0) {
            val existing = current[existingIndex]
            current[existingIndex] = existing.copy(
                quantity = (existing.quantity + item.quantity).coerceAtMost(CartItem.MAX_QUANTITY)
            )
        } else {
            current.add(item)
        }
        cartDataStore.saveCartItems(current)
    }

    override suspend fun removeItem(itemId: String) = mutationMutex.withLock {
        val current = cartDataStore.cartItems.first().filter { it.id != itemId }
        cartDataStore.saveCartItems(current)
    }

    override suspend fun updateQuantity(itemId: String, quantity: Int) = mutationMutex.withLock {
        val current = cartDataStore.cartItems.first().toMutableList()
        val index = current.indexOfFirst { it.id == itemId }
        if (index >= 0) {
            current[index] = current[index].copy(quantity = quantity.coerceIn(CartItem.MIN_QUANTITY, CartItem.MAX_QUANTITY))
            cartDataStore.saveCartItems(current)
        }
    }

    override suspend fun clearCart() = mutationMutex.withLock {
        cartDataStore.saveCartItems(emptyList())
    }

    override suspend fun mergeItems(productId: String, size: String): CartItem? = mutationMutex.withLock {
        val current = cartDataStore.cartItems.first().toMutableList()
        val matching = current.filter { it.productId == productId && it.size.rawValue == size }
        if (matching.size < 2) return@withLock null
        val merged = matching.first().copy(
            quantity = matching.sumOf { it.quantity }.coerceAtMost(CartItem.MAX_QUANTITY)
        )
        val remaining = current.filter { !(it.productId == productId && it.size.rawValue == size) }
        cartDataStore.saveCartItems(remaining + merged)
        merged
    }

    override suspend fun retainValidCartItems(validProductIds: Set<String>) = mutationMutex.withLock {
        cartDataStore.retainValidProductIds(validProductIds)
    }
}
