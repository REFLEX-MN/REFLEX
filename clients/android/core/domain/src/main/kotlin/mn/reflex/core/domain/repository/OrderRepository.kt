package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderTimeline

interface OrderRepository {
    fun getOrdersByUser(userId: String): Flow<List<Order>>
    suspend fun getOrder(orderId: String): Order?
    fun listenToOrder(orderId: String): Flow<Order?>

    /** Server-derived status timeline (owner or admin only); throws when unavailable. */
    suspend fun getOrderTimeline(orderId: String): OrderTimeline
    suspend fun hideOrderFromHistory(orderId: String)
    suspend fun restoreOrderToHistory(orderId: String)
}
