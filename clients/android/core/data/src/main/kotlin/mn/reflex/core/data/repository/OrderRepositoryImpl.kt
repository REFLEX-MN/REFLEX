package mn.reflex.core.data.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.data.backend.CustomerOrderApiClient
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.repository.OrderRepository
import mn.reflex.core.network.firebase.FirestoreOrderDataSource
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class OrderRepositoryImpl @Inject constructor(
    private val orderDataSource: FirestoreOrderDataSource,
    private val customerOrderApiClient: CustomerOrderApiClient
) : OrderRepository {

    override fun getOrdersByUser(userId: String): Flow<List<Order>> =
        orderDataSource.getOrdersByUser(userId)

    override suspend fun getOrder(orderId: String): Order? = orderDataSource.getOrder(orderId)

    override fun listenToOrder(orderId: String): Flow<Order?> = orderDataSource.listenToOrder(orderId)

    override suspend fun getOrderTimeline(orderId: String): OrderTimeline =
        customerOrderApiClient.fetchOrderTimeline(orderId)

    override suspend fun hideOrderFromHistory(orderId: String) = customerOrderApiClient.hideOrderFromHistory(orderId)

    override suspend fun restoreOrderToHistory(orderId: String) = customerOrderApiClient.restoreOrderToHistory(orderId)
}
