package mn.reflex.feature.checkout

import androidx.lifecycle.SavedStateHandle
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.BoxfoxGeoMetadata
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.QPayCheckoutSession
import mn.reflex.core.domain.model.QPayCheckoutStatus
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource
import mn.reflex.core.network.qpay.QPayDataSource
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class PickupCheckoutTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    @Test
    fun `direct pickup submits selected variant without address and preserves cart after payment`() = runTest(dispatcher) {
        val product = Product.samples.first().copy(
            stock = mapOf(ProductSize.M to 2),
            colors = listOf("Хар")
        )
        val cart = mockk<CartRepository>(relaxed = true)
        val products = mockk<ProductRepository>()
        coEvery { products.getProduct(product.id) } returns product
        val auth = mockk<AuthRepository>()
        every { auth.currentUser } returns flowOf(User(id = "customer", phone = "99112233"))
        val prefs = mockk<UserPreferencesDataStore>()
        every { prefs.lastCheckoutPhone } returns flowOf("")
        every { prefs.lastVerifiedCheckoutPhone } returns flowOf("99112233")
        every { prefs.lastVerifiedCheckoutPhoneAtMs } returns flowOf(System.currentTimeMillis())
        every { prefs.lastVerifiedCheckoutPhoneUserId } returns flowOf("customer")
        every { prefs.lastCheckoutDistrict } returns flowOf("")
        every { prefs.lastCheckoutDistrictId } returns flowOf(null)
        every { prefs.lastCheckoutKhoroo } returns flowOf("")
        every { prefs.lastCheckoutHorooId } returns flowOf(null)
        every { prefs.lastCheckoutBuilding } returns flowOf("")
        every { prefs.lastCheckoutApartment } returns flowOf("")
        val metadata = mockk<FirestoreDeliveryMetadataDataSource>()
        coEvery { metadata.getBoxfoxGeoMetadata() } returns BoxfoxGeoMetadata()
        val invoice = QPayInvoice(invoiceId = "pickup-invoice", qrText = "qr")
        val qpay = mockk<QPayDataSource>()
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) } returns
            QPayCheckoutSession("pickup-order", product.effectivePrice, 0, product.effectivePrice, invoice)
        val sessions = CheckoutSessionStore()
        val analytics = mockk<AnalyticsTracker>(relaxed = true)
        val checkout = CheckoutViewModel(
            SavedStateHandle(mapOf(
                "buyNowProductId" to product.id,
                "buyNowSize" to ProductSize.M.rawValue,
                "buyNowColor" to "Хар"
            )), cart, products, auth, mockk<FirebaseAuthDataSource>(), qpay, prefs, sessions, analytics, metadata,
            mockk<mn.reflex.core.domain.repository.CouponRepository>(relaxed = true) { every { coupons } returns kotlinx.coroutines.flow.MutableStateFlow(emptyList()); io.mockk.coEvery { quote(any(), any()) } returns mn.reflex.core.domain.model.OrderQuote(60_000, 0, total = 60_000) }
        )
        // The route selects pickup while the product is still loading.
        checkout.setDeliveryOption(DeliveryOption.PICKUP)
        advanceUntilIdle()

        val state = checkout.uiState.value
        assertEquals(DeliveryOption.PICKUP, state.deliveryOption)
        assertEquals(0L, state.summary.deliveryFee)
        assertEquals(product.effectivePrice, state.summary.total)
        assertEquals(1, state.items.size)
        assertEquals(ProductSize.M, state.items.single().size)
        assertEquals("Хар", state.items.single().color)
        assertTrue(checkout.canAttemptPayment)
        verify(exactly = 0) { cart.cartItems }

        checkout.proceedToPayment()
        advanceUntilIdle()
        coVerify(exactly = 1) {
            qpay.createCheckoutSession(
                match { it.size == 1 && it.single().productId == product.id &&
                    it.single().size == ProductSize.M.rawValue && it.single().color == "Хар" && it.single().quantity == 1 },
                "pickup", any(), null, null, any()
            )
        }
        assertFalse(sessions.pendingSession.value!!.clearCartOnSuccess)
        assertEquals("pickup", sessions.pendingSession.value!!.deliveryOption)

        every { qpay.pollCheckoutStatus("pickup-order") } returns flowOf(
            QPayCheckoutStatus("pickup-order", "confirmed", "paid", true, "pickup-invoice", product.effectivePrice, "paid")
        )
        val payment = QPayPaymentViewModel(
            SavedStateHandle(mapOf("orderId" to "pickup-order", "amount" to product.effectivePrice)),
            qpay, cart, sessions, analytics
        )
        advanceUntilIdle()
        assertEquals("pickup-order", payment.uiState.value.completionResult?.orderId)
        assertEquals("pickup", payment.uiState.value.completionResult?.deliveryOption)
        coVerify(exactly = 0) { cart.clearCart() }
    }
}
