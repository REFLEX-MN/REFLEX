package mn.reflex.core.domain.repository

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.runningFold
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.AppliedCoupon
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.CartQuoteState
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.ProductSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CartQuotesTest {
    private val item = CartItem(productId = "dress", productName = "Dress", productImageUrl = null, size = ProductSize.M, unitPrice = 200_000)

    private fun quote(total: Long, vararg ids: String) = OrderQuote(
        subtotal = 200_000, deliveryFee = 0, discount = 15_000, total = total,
        appliedCoupons = ids.map { AppliedCoupon(it, CouponType.AMOUNT_OFF, it, 15_000) }
    )

    @Test
    fun `delivery, pickup, delivery waits for the newest delivery quote`() = runTest {
        val repository = GatedQuotes()
        val delivery = MutableStateFlow(DeliveryOption.DELIVERY)
        var state = CartQuoteState()
        backgroundScope.launch {
            repository.cartQuotes(flowOf("user"), flowOf(listOf(item)), delivery, flowOf(0))
                .runningFold(CartQuoteState()) { current, (key, settled) -> current.next(key, settled) }
                .collect { state = it }
        }

        runCurrent()
        repository.complete(DeliveryOption.DELIVERY, quote(191_000, "old"))
        runCurrent()
        assertEquals(listOf("old"), state.couponIds)

        delivery.value = DeliveryOption.PICKUP
        runCurrent()
        assertTrue(state.isPending)

        // Back to delivery before the pickup quote lands: same key as the old
        // delivery quote, but a new request is in flight.
        delivery.value = DeliveryOption.DELIVERY
        runCurrent()
        assertTrue(state.isPending)
        assertNull(state.couponIds)
        assertNull(state.quote)

        repository.complete(DeliveryOption.DELIVERY, quote(185_000, "new"))
        runCurrent()
        assertFalse(state.isPending)
        assertEquals(listOf("new"), state.couponIds)
        assertEquals(185_000L, state.quote?.total)
        assertEquals(3, repository.requests)
    }

    /** Each quote call waits until the test completes it for that delivery option. */
    private class GatedQuotes : CouponRepository {
        override val coupons = MutableStateFlow(emptyList<Coupon>())
        private val gates = mutableMapOf<DeliveryOption, CompletableDeferred<OrderQuote?>>()
        var requests = 0

        fun complete(option: DeliveryOption, quote: OrderQuote?) {
            gates.getValue(option).complete(quote)
        }

        override suspend fun refresh(force: Boolean) = Unit
        override suspend fun claim(coupon: Coupon): Coupon = coupon
        override suspend fun quote(items: List<CartItem>, deliveryOption: DeliveryOption): OrderQuote? {
            requests++
            return CompletableDeferred<OrderQuote?>().also { gates[deliveryOption] = it }.await()
        }
    }
}
