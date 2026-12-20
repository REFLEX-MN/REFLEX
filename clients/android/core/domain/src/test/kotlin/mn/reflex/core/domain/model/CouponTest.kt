package mn.reflex.core.domain.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CouponTest {
    private val now = 1_800_000_000_000L
    private val fiveOff = Coupon("five", "5k", CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000)
    private val tenOff = Coupon("ten", "10k", CouponType.AMOUNT_OFF, amount = 10_000, minSubtotal = 150_000)
    private val ship = Coupon("ship", "Ship", CouponType.FREE_DELIVERY, claimStatus = CouponClaimStatus.CLAIMED)

    @Test
    fun `card copy matches the A2 mock`() {
        assertEquals("-5,000₮", fiveOff.headline)
        assertEquals("50,000₮-с дээш", fiveOff.condition)
        assertEquals("Авах", fiveOff.claimLabel)
        assertEquals("Үнэгүй", ship.headline)
        assertEquals("хүргэлт", ship.condition)
        assertEquals("Авсан ✓", ship.claimLabel)
        assertEquals("Дууссан", fiveOff.copy(soldOut = true).claimLabel)
        assertEquals("купон · 50,000₮-с дээш", fiveOff.productLineText)
    }

    @Test
    fun `best offer is the biggest amount the price reaches, else free delivery`() {
        val coupons = listOf(fiveOff, tenOff, ship)
        assertEquals("ten", coupons.bestOffer(200_000, now)?.id)
        assertEquals("five", coupons.bestOffer(60_000, now)?.id)
        assertEquals("ship", coupons.bestOffer(10_000, now)?.id)
        assertNull(listOf(fiveOff).bestOffer(10_000, now))
    }

    @Test
    fun `used, sold out and out-of-window coupons are not offered`() {
        assertFalse(fiveOff.copy(claimStatus = CouponClaimStatus.USED).isOffered(now))
        assertFalse(fiveOff.copy(soldOut = true).isOffered(now))
        assertTrue(fiveOff.copy(soldOut = true, claimStatus = CouponClaimStatus.CLAIMED).isOffered(now))
        assertFalse(fiveOff.copy(endsAtMillis = now).isOffered(now))
        assertFalse(fiveOff.copy(startsAtMillis = now + 1).isOffered(now))
        assertEquals(listOf("five", "ten", "ship"), listOf(ship, tenOff, fiveOff).offered(now).map { it.id })
    }

    @Test
    fun `promo note prefers the biggest amount off`() {
        assertEquals("Купон -10,000₮", listOf(fiveOff, tenOff, ship).promoNote(now))
        assertEquals("Үнэгүй хүргэлтийн купон", listOf(ship).promoNote(now))
        assertNull(emptyList<Coupon>().promoNote(now))
    }

    private val item = CartItem(productId = "dress", productName = "Dress", productImageUrl = null, size = ProductSize.M, unitPrice = 60_000)
    private val quote = OrderQuote(
        subtotal = 60_000, deliveryFee = 0, discount = 5_000, total = 55_000,
        appliedCoupons = listOf(
            AppliedCoupon("five", CouponType.AMOUNT_OFF, "5k", 5_000),
            AppliedCoupon("ship", CouponType.FREE_DELIVERY, "Ship", 6_000)
        )
    )

    @Test
    fun `pay waits until the quote for this exact cart settles`() {
        val key = cartQuoteKey("user", listOf(item), DeliveryOption.DELIVERY, listOf("five"))
        val pending = CartQuoteState().next(key, null)
        assertTrue(pending.isPending)
        assertNull(pending.couponIds)

        val settled = pending.next(key, CartQuote(key, quote))
        assertEquals(listOf("five", "ship"), settled.couponIds)

        // A changed cart is pending again and keeps no older quote.
        val changedKey = cartQuoteKey("user", listOf(item.copy(quantity = 2)), DeliveryOption.DELIVERY, listOf("five"))
        val changed = settled.next(changedKey, null)
        assertTrue(changed.isPending)
        assertNull(changed.quote)
        assertNull(changed.cartQuote)
    }

    @Test
    fun `a failed or missing quote settles as no coupons at full price`() {
        val key = cartQuoteKey("user", listOf(item), DeliveryOption.DELIVERY, emptyList())
        val state = CartQuoteState().next(key, CartQuote(key, null))
        assertFalse(state.isPending)
        assertEquals(emptyList<String>(), state.couponIds)
        assertEquals(66_000, CartSummary(listOf(item), DeliveryOption.DELIVERY, state.quote).total)
        assertNull(CartSummary(listOf(item), DeliveryOption.DELIVERY, state.quote).displayCouponSavings)
    }

    @Test
    fun `quote key changes with customer, delivery, claimed coupons and retry`() {
        val base = cartQuoteKey("a", listOf(item), DeliveryOption.DELIVERY, listOf("five"))
        assertNotEquals(base, cartQuoteKey("b", listOf(item), DeliveryOption.DELIVERY, listOf("five")))
        assertNotEquals(base, cartQuoteKey("a", listOf(item), DeliveryOption.PICKUP, listOf("five")))
        assertNotEquals(base, cartQuoteKey("a", listOf(item), DeliveryOption.DELIVERY, listOf("five", "ship")))
        assertNotEquals(base, cartQuoteKey("a", listOf(item), DeliveryOption.DELIVERY, listOf("five"), retry = 1))
        assertEquals(base, cartQuoteKey("a", listOf(item), DeliveryOption.DELIVERY, listOf("five")))
    }

    @Test
    fun `cart totals show the quote with the waived delivery in the coupon line`() {
        val summary = CartSummary(listOf(item), DeliveryOption.DELIVERY, quote)
        assertEquals("6,000₮", summary.displayDeliveryFee)
        assertEquals("-11,000₮", summary.displayCouponSavings)
        assertEquals(55_000, summary.total)
    }

    @Test
    fun `every coupon error code has a short Mongolian message`() {
        CouponErrorCode.entries.forEach { code ->
            assertEquals(code, CouponErrorCode.fromRaw(code.rawValue))
            assertTrue(code.message.isNotBlank())
            assertFalse(code.message.contains("—"))
        }
        assertEquals(10, CouponErrorCode.entries.size)
        assertNull(CouponErrorCode.fromRaw("earlier_order_paid"))
    }
}
