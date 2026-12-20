package mn.reflex.core.data.backend

import java.time.Instant
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.CouponErrorCode
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.CouponSignInRequiredException
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CouponJsonTest {
    @Test
    fun `full coupon decodes every field`() {
        val coupon = CouponJson.decodeCoupons(
            """[{"id":"c1","title":"5k","type":"amount_off","amount":5000,"minSubtotal":50000,
               "startsAt":"2026-11-01T00:00:00.000Z","endsAt":"2026-12-01T00:00:00.000Z",
               "claimStatus":"claimed","soldOut":true,"extra":1}]"""
        ).single()
        assertEquals("c1", coupon.id)
        assertEquals(CouponType.AMOUNT_OFF, coupon.type)
        assertEquals(5_000, coupon.amount)
        assertEquals(50_000, coupon.minSubtotal)
        assertEquals(Instant.parse("2026-11-01T00:00:00Z").toEpochMilli(), coupon.startsAtMillis)
        assertEquals(Instant.parse("2026-12-01T00:00:00Z").toEpochMilli(), coupon.endsAtMillis)
        assertEquals(CouponClaimStatus.CLAIMED, coupon.claimStatus)
        assertTrue(coupon.soldOut)
    }

    @Test
    fun `thin coupons decode with defaults and unknown types are dropped`() {
        val coupons = CouponJson.decodeCoupons(
            """[{"id":"thin","type":"free_delivery"},{"id":"new","type":"percent_off","amount":10},
               {"id":"odd","type":"amount_off","claimStatus":"later"},{"title":"no id","type":"amount_off"}]"""
        )
        assertEquals(listOf("thin", "odd"), coupons.map { it.id })
        with(coupons.first()) {
            assertEquals(CouponType.FREE_DELIVERY, type)
            assertEquals(0, amount)
            assertNull(endsAtMillis)
            assertEquals(CouponClaimStatus.NONE, claimStatus)
            assertFalse(soldOut)
        }
        assertEquals(CouponClaimStatus.NONE, coupons.last().claimStatus)
        assertEquals(emptyList<Any>(), CouponJson.decodeCoupons("""{"not":"a list"}"""))
    }

    @Test
    fun `quote decodes applied coupons and defaults`() {
        val quote = CouponJson.decodeQuote(
            """{"subtotal":236600,"deliveryFee":0,"discount":15000,"total":221600,
               "appliedCoupons":[{"couponId":"c1","type":"amount_off","title":"15k","amount":15000},
                                 {"couponId":"c2","type":"free_delivery","title":"Ship","amount":6000}]}"""
        )
        assertEquals(listOf("c1", "c2"), quote.couponIds)
        assertEquals(6_000, quote.waivedDelivery)
        assertEquals(21_000, quote.savings)
        val bare = CouponJson.decodeQuote("""{"subtotal":10000,"deliveryFee":6000,"total":16000}""")
        assertEquals(0, bare.discount)
        assertEquals(emptyList<String>(), bare.couponIds)
    }

    @Test
    fun `quote body leaves couponIds out so the server picks the best coupons`() {
        assertEquals(
            """{"items":[{"productId":"dress","size":"M","quantity":1}],"deliveryOption":"pickup"}""",
            CouponJson.quoteBody(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "PICKUP")
        )
    }

    @Test
    fun `each coupon error code maps to its message`() {
        CouponErrorCode.entries.forEach { code ->
            val error = CouponJson.error(409, """{"error":"server text","code":"${code.rawValue}","details":{"couponId":"c1"}}""")
            assertEquals(code, (error as CouponException).code)
            assertEquals(code.message, error.message)
        }
        assertTrue(CouponJson.error(401, "") is CouponSignInRequiredException)
        assertEquals("server text", CouponJson.error(500, """{"error":"server text","code":"other"}""").message)
    }
}
