package mn.reflex.feature.profile

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.model.OrderTimelineStep
import mn.reflex.core.domain.model.OrderTimelineStepType
import mn.reflex.core.domain.repository.OrderRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class OrderDetailViewModelTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun `shows order when listener returns order`() = runTest(dispatcher) {
        val order = order("order-1")
        val viewModel = OrderDetailViewModel(
            FakeOrderRepository(orderFlow = MutableStateFlow(order))
        )

        viewModel.loadOrder("order-1")
        advanceUntilIdle()

        assertEquals(order, viewModel.uiState.value.order)
        assertFalse(viewModel.uiState.value.isLoading)
        assertNull(viewModel.uiState.value.error)
    }

    @Test
    fun `shows missing order error instead of loading forever`() = runTest(dispatcher) {
        val viewModel = OrderDetailViewModel(
            FakeOrderRepository(orderFlow = MutableStateFlow(null))
        )

        viewModel.loadOrder("missing")
        advanceUntilIdle()

        assertNull(viewModel.uiState.value.order)
        assertFalse(viewModel.uiState.value.isLoading)
        assertEquals("Захиалга олдсонгүй", viewModel.uiState.value.error)
    }

    @Test
    fun `shows listener error instead of loading forever`() = runTest(dispatcher) {
        val viewModel = OrderDetailViewModel(
            FakeOrderRepository(orderFlow = flow { throw IllegalStateException("denied") })
        )

        viewModel.loadOrder("denied")
        advanceUntilIdle()

        assertNull(viewModel.uiState.value.order)
        assertFalse(viewModel.uiState.value.isLoading)
        assertEquals("Захиалга ачаалахад алдаа гарлаа", viewModel.uiState.value.error)
    }

    @Test
    fun `loads server timeline alongside the order`() = runTest(dispatcher) {
        val timeline = OrderTimeline(
            orderId = "order-1",
            status = "paid",
            steps = listOf(
                OrderTimelineStep(OrderTimelineStepType.CREATED, atMillis = 1_700_000_000_000L, done = true),
                OrderTimelineStep(OrderTimelineStepType.PAID, atMillis = 1_700_000_100_000L, done = true),
                OrderTimelineStep(OrderTimelineStepType.DELIVERED, atMillis = null, done = false)
            )
        )
        val viewModel = OrderDetailViewModel(
            FakeOrderRepository(orderFlow = MutableStateFlow(order("order-1")), timeline = timeline)
        )

        viewModel.loadOrder("order-1")
        advanceUntilIdle()

        assertEquals(timeline, viewModel.uiState.value.timeline)
    }

    @Test
    fun `timeline failure leaves the synthesized fallback in place`() = runTest(dispatcher) {
        val viewModel = OrderDetailViewModel(
            FakeOrderRepository(orderFlow = MutableStateFlow(order("order-1")), timeline = null)
        )

        viewModel.loadOrder("order-1")
        advanceUntilIdle()

        assertNull(viewModel.uiState.value.timeline)
        assertEquals("order-1", viewModel.uiState.value.order?.id)
    }

    private fun order(id: String): Order = Order(
        id = id,
        phone = "99112233",
        items = emptyList(),
        deliveryOption = DeliveryOption.DELIVERY,
        subtotal = 10_000L,
        deliveryFee = 6_000L,
        total = 16_000L
    )
}

private class FakeOrderRepository(
    private val orderFlow: Flow<Order?>,
    private val timeline: OrderTimeline? = null
) : OrderRepository {
    override fun getOrdersByUser(userId: String): Flow<List<Order>> = MutableStateFlow(emptyList())
    override suspend fun getOrder(orderId: String): Order? = null
    override fun listenToOrder(orderId: String): Flow<Order?> = orderFlow
    override suspend fun getOrderTimeline(orderId: String): OrderTimeline =
        timeline ?: throw IllegalStateException("timeline unavailable")
    override suspend fun hideOrderFromHistory(orderId: String) = Unit
    override suspend fun restoreOrderToHistory(orderId: String) = Unit
}
