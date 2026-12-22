package mn.reflex.feature.checkout

import androidx.lifecycle.SavedStateHandle
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.AppliedCoupon
import mn.reflex.core.domain.model.BoxfoxGeoMetadata
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.CouponErrorCode
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.QPayCheckoutSession
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource
import mn.reflex.core.network.qpay.CheckoutBusyException
import mn.reflex.core.network.qpay.EarlierOrderPaidException
import mn.reflex.core.network.qpay.QPayDataSource
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Coupons at checkout: the quote gate, couponIds on the request and the new error codes. */
@OptIn(ExperimentalCoroutinesApi::class)
class CheckoutCouponTest {
    private val dispatcher = StandardTestDispatcher()
    private val user = User(id = "account-a", phone = "99112233")
    private val item = CartItem(productId = "dress", productName = "Платье", productImageUrl = null, size = ProductSize.M, unitPrice = 60_000L)
    private val invoice = QPayInvoice("invoice-1", "qr")
    private val store = CheckoutSessionStore()
    private val qpay = mockk<QPayDataSource>()
    private val coupons = FakeCoupons()
    private val preferences = mockk<UserPreferencesDataStore>(relaxed = true) {
        every { lastCheckoutPhone } returns flowOf(user.phone)
        every { lastVerifiedCheckoutPhone } returns flowOf(user.phone)
        every { lastVerifiedCheckoutPhoneAtMs } returns flowOf(System.currentTimeMillis())
        every { lastVerifiedCheckoutPhoneUserId } returns flowOf(user.id)
        every { lastCheckoutDistrict } returns flowOf("")
        every { lastCheckoutDistrictId } returns flowOf(null)
        every { lastCheckoutKhoroo } returns flowOf("")
        every { lastCheckoutHorooId } returns flowOf(null)
        every { lastCheckoutBuilding } returns flowOf("")
        every { lastCheckoutApartment } returns flowOf("")
    }
    private val sentCouponIds = mutableListOf<List<String>>()
    private val sentKeys = mutableListOf<String>()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any(), any()) } answers {
            sentKeys += arg<String>(5)
            sentCouponIds += arg<List<String>>(6)
            QPayCheckoutSession("order-1", 60_000L, 0L, 55_000L, invoice)
        }
    }

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun viewModel() = CheckoutViewModel(
        savedStateHandle = SavedStateHandle(),
        cartRepository = mockk<CartRepository> { every { cartItems } returns flowOf(listOf(item)) },
        productRepository = mockk(relaxed = true),
        authRepository = mockk<AuthRepository> { every { currentUser } returns MutableStateFlow(user) },
        authDataSource = mockk(relaxed = true),
        qpayDataSource = qpay,
        userPrefs = preferences,
        checkoutSessionStore = store,
        analyticsTracker = mockk<AnalyticsTracker>(relaxed = true),
        deliveryMetadataDataSource = mockk<FirestoreDeliveryMetadataDataSource> {
            coEvery { getBoxfoxGeoMetadata() } returns BoxfoxGeoMetadata(emptyList(), emptyList())
        },
        couponRepository = coupons
    ).also { it.setDeliveryOption(DeliveryOption.PICKUP) }

    private val quote = OrderQuote(
        subtotal = 60_000, deliveryFee = 0, discount = 5_000, total = 55_000,
        appliedCoupons = listOf(AppliedCoupon("five", CouponType.AMOUNT_OFF, "5k", 5_000))
    )

    @Test
    fun `pay waits for this cart's quote, then sends its couponIds`() = runTest(dispatcher) {
        val gate = CompletableDeferred<OrderQuote?>()
        coupons.nextQuote = { gate.await() }
        val checkout = viewModel()
        advanceUntilIdle()
        assertTrue(checkout.uiState.value.quoteState.isPending)

        checkout.proceedToPayment()
        advanceUntilIdle()
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any(), any()) }

        gate.complete(quote)
        advanceUntilIdle()
        assertEquals(55_000L, checkout.uiState.value.pricedSummary.total)
        assertEquals("-5,000₮", checkout.uiState.value.pricedSummary.displayCouponSavings)
        checkout.proceedToPayment()
        advanceUntilIdle()
        assertEquals(listOf(listOf("five")), sentCouponIds)
    }

    @Test
    fun `failed quote blocks invoice until a successful retry`() = runTest(dispatcher) {
        coupons.nextQuote = { null }
        val checkout = viewModel()
        advanceUntilIdle()
        assertTrue(checkout.uiState.value.quoteState.failed)
        checkout.proceedToPayment()
        advanceUntilIdle()
        assertTrue(sentKeys.isEmpty())

        coupons.nextQuote = { quote }
        checkout.retryQuote()
        advanceUntilIdle()
        checkout.proceedToPayment()
        advanceUntilIdle()
        assertEquals(listOf(listOf("five")), sentCouponIds)
    }

    @Test
    fun `a successful quote without coupons preserves the pre-coupon key`() = runTest(dispatcher) {
        coupons.nextQuote = { OrderQuote(60_000, 0, total = 60_000) }
        val checkout = viewModel()
        advanceUntilIdle()
        assertEquals(60_000L, checkout.uiState.value.pricedSummary.total)

        checkout.proceedToPayment()
        advanceUntilIdle()
        assertEquals(listOf(emptyList<String>()), sentCouponIds)
        val state = checkout.uiState.value
        val legacyFingerprint = state.checkoutRequestFingerprint(user.id, null)
        assertEquals(legacyFingerprint, state.checkoutRequestFingerprint(user.id, null, couponIds = emptyList()))
        assertNotEquals(legacyFingerprint, state.checkoutRequestFingerprint(user.id, null, couponIds = listOf("five")))
    }

    @Test
    fun `a coupon error shows its message and re-quotes before the next pay`() = runTest(dispatcher) {
        coupons.nextQuote = { quote }
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any(), any()) } throws
            CouponException(CouponErrorCode.CHANGED)
        val checkout = viewModel()
        advanceUntilIdle()
        val quotesBefore = coupons.quoteCalls

        checkout.proceedToPayment()
        advanceUntilIdle()

        assertEquals(CouponErrorCode.CHANGED.message, checkout.uiState.value.error)
        assertTrue(coupons.quoteCalls > quotesBefore)
        assertTrue(coupons.forcedRefreshes > 0)
        assertEquals(false, checkout.uiState.value.quoteState.isPending)
    }

    @Test
    fun `earlier_order_paid opens that order instead of an error`() = runTest(dispatcher) {
        coupons.nextQuote = { OrderQuote(60_000, 0, total = 60_000) }
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any(), any()) } throws
            EarlierOrderPaidException("order-a")
        val checkout = viewModel()
        advanceUntilIdle()

        checkout.proceedToPayment()
        advanceUntilIdle()

        assertEquals("order-a", checkout.uiState.value.earlierPaidOrderId)
        assertEquals(null, checkout.uiState.value.error)
        checkout.consumeEarlierPaidOrder()
        assertEquals(null, checkout.uiState.value.earlierPaidOrderId)
    }

    @Test
    fun `a busy checkout shows a retry that reuses the same key`() = runTest(dispatcher) {
        coupons.nextQuote = { OrderQuote(60_000, 0, total = 60_000) }
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any(), any()) } answers {
            sentKeys += arg<String>(5)
            throw CheckoutBusyException()
        }
        val checkout = viewModel()
        advanceUntilIdle()

        checkout.proceedToPayment()
        advanceUntilIdle()
        assertTrue(checkout.uiState.value.canRetryPayment)
        assertEquals("Өмнөх төлбөрийг шалгаж байна. Хэдэн секундын дараа дахин оролдоно уу.", checkout.uiState.value.error)

        checkout.proceedToPayment()
        advanceUntilIdle()
        assertEquals(2, sentKeys.size)
        assertEquals(sentKeys[0], sentKeys[1])
    }

    private class FakeCoupons : CouponRepository {
        override val coupons = MutableStateFlow(
            listOf(Coupon("five", "5k", CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000, claimStatus = CouponClaimStatus.CLAIMED))
        )
        var nextQuote: suspend () -> OrderQuote? = { null }
        var quoteCalls = 0
        var forcedRefreshes = 0
        override suspend fun refresh(force: Boolean) {
            if (force) forcedRefreshes++
        }
        override suspend fun claim(coupon: Coupon): Coupon = coupon
        override suspend fun quote(items: List<CartItem>, deliveryOption: DeliveryOption): OrderQuote? {
            quoteCalls++
            return nextQuote()
        }
    }
}
