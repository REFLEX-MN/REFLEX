package mn.reflex

import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OrderStatusChangeTrackerTest {

    @Test
    fun `first order snapshot only seeds cache`() {
        val tracker = OrderStatusChangeTracker()

        val changed = tracker.changedOrderIds(listOf(order("order-1", OrderStatus.PENDING)))

        assertTrue(changed.isEmpty())
    }

    @Test
    fun `returns order id when known order status changes`() {
        val tracker = OrderStatusChangeTracker()
        tracker.changedOrderIds(listOf(order("order-1", OrderStatus.PENDING)))

        val changed = tracker.changedOrderIds(listOf(order("order-1", OrderStatus.CONFIRMED)))

        assertEquals(listOf("order-1"), changed)
    }

    @Test
    fun `does not mark newly added order as changed`() {
        val tracker = OrderStatusChangeTracker()
        tracker.changedOrderIds(listOf(order("order-1", OrderStatus.PENDING)))

        val changed = tracker.changedOrderIds(
            listOf(
                order("order-1", OrderStatus.PENDING),
                order("order-2", OrderStatus.CONFIRMED)
            )
        )

        assertTrue(changed.isEmpty())
    }

    @Test
    fun `reset makes next snapshot seed only`() {
        val tracker = OrderStatusChangeTracker()
        tracker.changedOrderIds(listOf(order("order-1", OrderStatus.PENDING)))
        tracker.reset()

        val changed = tracker.changedOrderIds(listOf(order("order-1", OrderStatus.CONFIRMED)))

        assertTrue(changed.isEmpty())
    }

    private fun order(id: String, status: OrderStatus): Order = Order(
        id = id,
        phone = "99112233",
        items = emptyList(),
        deliveryOption = DeliveryOption.DELIVERY,
        subtotal = 10_000L,
        deliveryFee = 6_000L,
        total = 16_000L,
        status = status
    )
}
