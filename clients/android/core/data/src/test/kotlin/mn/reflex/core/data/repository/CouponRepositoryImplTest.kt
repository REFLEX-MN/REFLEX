package mn.reflex.core.data.repository

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import mn.reflex.core.data.backend.CouponApi
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.domain.repository.ClaimOutcome
import mn.reflex.core.domain.repository.claimOutcome
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CouponRepositoryImplTest {
    private var userId: String? = "alice"
    private var clock = 0L
    private val api = FakeCouponApi()
    private val repository = CouponRepositoryImpl(api, { userId }, { clock })

    private fun coupon(id: String, status: CouponClaimStatus = CouponClaimStatus.NONE) =
        Coupon(id, id, CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000, claimStatus = status)

    @Test
    fun `a list that lands after an account switch is dropped`() = runTest {
        val gate = CompletableDeferred<List<Coupon>>()
        api.nextList = { gate.await() }
        val refresh = async { repository.refresh() }
        runCurrent()
        userId = "bob"
        gate.complete(listOf(coupon("alice-claimed", CouponClaimStatus.CLAIMED)))
        refresh.await()
        assertEquals(emptyList<Coupon>(), repository.coupons.value)

        // Bob's own refresh loads his list.
        api.nextList = { listOf(coupon("bob-list")) }
        repository.refresh()
        assertEquals(listOf("bob-list"), repository.coupons.value.map { it.id })
    }

    @Test
    fun `refresh for a new customer clears the old list first`() = runTest {
        api.nextList = { listOf(coupon("alice", CouponClaimStatus.CLAIMED)) }
        repository.refresh()
        userId = "bob"
        api.nextList = { error("offline") }
        repository.refresh()
        assertEquals(emptyList<Coupon>(), repository.coupons.value)
    }

    @Test
    fun `a claim that lands after an account switch is dropped`() = runTest {
        api.nextList = { listOf(coupon("c1")) }
        repository.refresh()
        val gate = CompletableDeferred<Coupon>()
        api.nextClaim = { gate.await() }
        val claim = async { repository.claimOutcome(coupon("c1")) }
        runCurrent()
        userId = "bob"
        gate.complete(coupon("c1", CouponClaimStatus.CLAIMED))
        assertEquals(ClaimOutcome.Dropped, claim.await())
        assertEquals(CouponClaimStatus.NONE, repository.coupons.value.single().claimStatus)
    }

    @Test
    fun `claim updates the list and a signed-out claim asks for sign-in`() = runTest {
        api.nextList = { listOf(coupon("c1")) }
        api.nextClaim = { coupon("c1", CouponClaimStatus.CLAIMED) }
        assertEquals(ClaimOutcome.Claimed, repository.claimOutcome(coupon("c1")))
        assertEquals(CouponClaimStatus.CLAIMED, repository.coupons.value.single().claimStatus)

        userId = null
        assertEquals(ClaimOutcome.SignInRequired, repository.claimOutcome(coupon("c2")))
    }

    @Test
    fun `fresh list is reused for a minute per customer`() = runTest {
        api.nextList = { listOf(coupon("c1")) }
        repository.refresh()
        repository.refresh()
        assertEquals(1, api.listCalls)
        clock = 61_000
        repository.refresh()
        assertEquals(2, api.listCalls)
        repository.refresh(force = true)
        assertEquals(3, api.listCalls)
    }

    @Test
    fun `a failed quote and a signed-out quote count as no coupons`() = runTest {
        val item = CartItem(productId = "dress", productName = "Dress", productImageUrl = null, size = ProductSize.M, unitPrice = 60_000)
        api.nextQuote = { error("route missing") }
        assertNull(repository.quote(listOf(item), DeliveryOption.DELIVERY))
        userId = null
        api.nextQuote = { OrderQuote(60_000, 6_000, 0, 66_000) }
        assertNull(repository.quote(listOf(item), DeliveryOption.DELIVERY))
        assertEquals(1, api.quoteCalls)
    }

    private class FakeCouponApi : CouponApi {
        var nextList: suspend () -> List<Coupon> = { emptyList() }
        var nextClaim: suspend () -> Coupon = { error("no claim") }
        var nextQuote: suspend () -> OrderQuote = { error("no quote") }
        var listCalls = 0
        var quoteCalls = 0
        override suspend fun fetchCoupons(signedIn: Boolean): List<Coupon> { listCalls++; return nextList() }
        override suspend fun claim(couponId: String): Coupon = nextClaim()
        override suspend fun quote(items: List<QPayCheckoutItemRequest>, deliveryOption: String): OrderQuote {
            quoteCalls++
            return nextQuote()
        }
    }
}
