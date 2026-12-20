package mn.reflex

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.OrderRepository

@Singleton
class OrderUpdateMonitor @Inject constructor(
    @ApplicationContext private val context: Context,
    private val authRepository: AuthRepository,
    private val orderRepository: OrderRepository,
    private val userPreferencesDataStore: UserPreferencesDataStore
) {
    private val tracker = OrderStatusChangeTracker()
    private var job: Job? = null

    fun start(scope: CoroutineScope) {
        if (job?.isActive == true) return

        job = scope.launch {
            authRepository.currentUser.collectLatest { user ->
                tracker.reset()
                if (user == null) return@collectLatest

                orderRepository.getOrdersByUser(user.id).collect { orders ->
                    val changedOrderId = tracker.changedOrderIds(orders).lastOrNull()
                    if (changedOrderId != null && userPreferencesDataStore.orderNotifications.first()) {
                        OrderUpdateBadgeStore.markUnread(context, changedOrderId)
                    }
                }
            }
        }
    }
}

internal class OrderStatusChangeTracker {
    private var previousStatuses: Map<String, OrderStatus>? = null

    fun changedOrderIds(orders: List<Order>): List<String> {
        val previous = previousStatuses
        val current = orders.associate { it.id to it.status }
        previousStatuses = current

        if (previous == null) return emptyList()

        return orders
            .filter { order -> previous[order.id]?.let { it != order.status } == true }
            .map { it.id }
    }

    fun reset() {
        previousStatuses = null
    }
}
