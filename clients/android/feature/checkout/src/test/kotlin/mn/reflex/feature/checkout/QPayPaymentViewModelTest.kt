package mn.reflex.feature.checkout

import androidx.lifecycle.SavedStateHandle
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.common.Constants
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.data.session.PendingCheckoutSession
import mn.reflex.core.domain.model.PaymentStatus
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.QPayCheckoutStatus
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.network.qpay.OrderAlreadyPaidException
import mn.reflex.core.network.qpay.QPayDataSource
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class QPayPaymentViewModelTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun pendingPayment(source: QPayDataSource): QPayPaymentViewModel {
        val store = CheckoutSessionStore().apply {
            setPendingSession(orderId = "order", invoice = QPayInvoice(invoiceId = "inv", qrText = "qr"),
                amount = 25000L, itemCount = 1)
        }
        return QPayPaymentViewModel(
            SavedStateHandle(mapOf("orderId" to "order")), source, mockk(relaxed = true),
            store, mockk(relaxed = true)
        )
    }

    private val pendingStatus = QPayCheckoutStatus(
        orderId = "order", status = "pending", paymentStatus = "awaiting_payment",
        isPaid = false, invoiceId = "inv", sessionState = "awaiting_payment"
    )

    @Test
    fun `resume replaces a poll that failed during the foreground check`() = runTest(dispatcher) {
        val source = mockk<QPayDataSource>()
        val failPoll = CompletableDeferred<Unit>()
        val finishCheck = CompletableDeferred<Unit>()
        every { source.pollCheckoutStatus("order") } returns flow<QPayCheckoutStatus> {
            failPoll.await()
            error("offline")
        } andThen flowOf(pendingStatus.copy(isPaid = true, paymentStatus = "paid", status = "confirmed"))
        coEvery { source.getCheckoutStatus("order") } coAnswers { finishCheck.await(); pendingStatus }
        val viewModel = pendingPayment(source)
        runCurrent()
        viewModel.onAppResumed()
        runCurrent()
        failPoll.complete(Unit)
        runCurrent()
        assertTrue(viewModel.uiState.value.statusUnknown)
        finishCheck.complete(Unit)
        runCurrent()
        verify(exactly = 2) { source.pollCheckoutStatus("order") }
        assertTrue(viewModel.uiState.value.isPaid)
    }

    @Test
    fun `pending retry after failed cancel restores the countdown`() = runTest(dispatcher) {
        val source = mockk<QPayDataSource>()
        every { source.pollCheckoutStatus("order") } returns emptyFlow()
        coEvery { source.cancelCheckout("order") } throws IllegalStateException("offline")
        coEvery { source.getCheckoutStatus("order") } returns pendingStatus
        val viewModel = pendingPayment(source)
        runCurrent()
        viewModel.cancel()
        runCurrent()
        assertTrue(viewModel.uiState.value.statusUnknown)
        viewModel.retryStatusCheck()
        runCurrent()
        val remaining = viewModel.uiState.value.remainingSeconds
        advanceTimeBy(10_000)
        runCurrent()
        assertEquals(remaining - 10, viewModel.uiState.value.remainingSeconds)
        verify(exactly = 2) { source.pollCheckoutStatus("order") }
    }

    @Test
    fun `paid invoice finalizes order clears cart and emits real order id`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-1",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-1",
                invoice = invoice,
                amount = 246000L,
                itemCount = 2
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-1") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "order-1",
                status = "confirmed",
                paymentStatus = "paid",
                isPaid = true,
                invoiceId = "invoice-1",
                paidAmount = 246000L,
                sessionState = "paid"
            )
        )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-1", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        val completion = viewModel.uiState.value.completionResult
        assertEquals("order-1", completion?.orderId)
        assertEquals(PaymentStatus.PAID, completion?.paymentStatus)
        assertTrue(viewModel.uiState.value.isPaid)
        assertEquals(
            PendingCheckoutSession.FINALIZATION_FINALIZED,
            checkoutSessionStore.pendingSession.value?.finalizationState
        )

        coVerify(exactly = 1) { cartRepository.clearCart() }
        verify {
            analyticsTracker.trackEvent(
                "order_finalize_started",
                mapOf(
                    "transaction_id" to "order-1",
                    "invoice_id" to "invoice-1",
                    "item_count" to "2",
                    "value" to "246000",
                    "currency" to "MNT",
                    "delivery_option" to "delivery"
                )
            )
        }
        verify {
            analyticsTracker.trackEvent(
                "purchase",
                mapOf(
                    "transaction_id" to "order-1",
                    "invoice_id" to "invoice-1",
                    "value" to "246000",
                    "currency" to "MNT",
                    "items_count" to "2"
                )
            )
        }
    }

    @Test
    fun `paid buy now invoice finalizes without clearing cart`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-buy-now",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-buy-now",
                invoice = invoice,
                amount = 99000L,
                clearCartOnSuccess = false
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-buy-now") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "order-buy-now",
                status = "confirmed",
                paymentStatus = "paid",
                isPaid = true,
                invoiceId = "invoice-buy-now",
                paidAmount = 99000L,
                sessionState = "paid"
            )
        )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-buy-now", "amount" to 99000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertEquals("order-buy-now", viewModel.uiState.value.completionResult?.orderId)
        assertEquals(
            PendingCheckoutSession.FINALIZATION_FINALIZED,
            checkoutSessionStore.pendingSession.value?.finalizationState
        )
        coVerify(exactly = 0) { cartRepository.clearCart() }
    }

    @Test
    fun `payment timeout does not create order`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-timeout",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-timeout",
                invoice = invoice,
                amount = 50000L,
                itemCount = 1
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-timeout") } returns emptyFlow()
        coEvery { qpayDataSource.getCheckoutStatus("order-timeout") } returns QPayCheckoutStatus(
            orderId = "order-timeout", status = "cancelled", paymentStatus = "expired", isPaid = false,
            invoiceId = "invoice-timeout", paidAmount = null, sessionState = "expired"
        )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-timeout", "amount" to 50000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceTimeBy(Constants.QPAY_TIMEOUT_MS + 1000)
        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.isClosed)
        assertTrue(!viewModel.uiState.value.isPolling)
        coVerify(exactly = 0) { cartRepository.clearCart() }
        verify {
            analyticsTracker.trackEvent(
                "payment_timeout",
                mapOf(
                    "transaction_id" to "order-timeout",
                    "invoice_id" to "invoice-timeout"
                )
            )
        }
    }

    @Test
    fun `failed payment status stops polling and keeps cart`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-failed",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-failed",
                invoice = invoice,
                amount = 50000L,
                itemCount = 1
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-failed") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "order-failed",
                status = "pending",
                paymentStatus = "failed",
                isPaid = false,
                invoiceId = "invoice-failed",
                paidAmount = null,
                sessionState = "failed"
            )
        )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-failed", "amount" to 50000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertEquals("Төлбөр амжилтгүй боллоо. Дахин оролдоно уу.", viewModel.uiState.value.error)
        assertTrue(!viewModel.uiState.value.isPolling)
        assertNull(viewModel.uiState.value.completionResult)
        assertNotNull(checkoutSessionStore.pendingSession.value)
        coVerify(exactly = 0) { cartRepository.clearCart() }
        verify {
            analyticsTracker.trackEvent(
                "payment_failure",
                mapOf(
                    "transaction_id" to "order-failed",
                    "invoice_id" to "invoice-failed",
                    "reason_code" to "failed"
                )
            )
        }

        coEvery { qpayDataSource.getCheckoutStatus("order-failed") } returns QPayCheckoutStatus(
            orderId = "order-failed", status = "confirmed", paymentStatus = "paid", isPaid = true,
            invoiceId = invoice.invoiceId, paidAmount = 50000L, sessionState = "paid"
        )
        viewModel.onAppResumed()
        advanceUntilIdle()
        assertEquals("order-failed", viewModel.uiState.value.completionResult?.orderId)
        coVerify(exactly = 1) { cartRepository.clearCart() }
    }

    @Test
    fun `expired payment status enters timeout state`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-backend-expired",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            pendingRequestKey("expired-checkout")
            setPendingSession(
                orderId = "order-backend-expired",
                invoice = invoice,
                amount = 50000L,
                itemCount = 1
            )
        }
        val requestKey = checkoutSessionStore.pendingRequestKey("expired-checkout")

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-backend-expired") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "order-backend-expired",
                status = "pending",
                paymentStatus = "expired",
                isPaid = false,
                invoiceId = "invoice-backend-expired",
                paidAmount = null,
                sessionState = "expired"
            )
        )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-backend-expired", "amount" to 50000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.isClosed)
        assertTrue(!viewModel.uiState.value.isPolling)
        assertEquals("order-backend-expired", checkoutSessionStore.pendingSession.value?.orderId)
        assertNotEquals(requestKey, checkoutSessionStore.pendingRequestKey("expired-checkout"))
        coVerify(exactly = 0) { cartRepository.clearCart() }
    }

    @Test
    fun `screen and cancel track qpay parity events`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-cancel",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-cancel",
                invoice = invoice,
                amount = 88000L,
                itemCount = 3
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-cancel") } returns emptyFlow()
        coEvery { qpayDataSource.cancelCheckout("order-cancel") } returns Unit

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-cancel", "amount" to 88000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        runCurrent()
        viewModel.trackScreen()
        viewModel.trackScreen()
        viewModel.cancel()
        runCurrent()

        verify(exactly = 1) {
            analyticsTracker.trackEvent(
                "screen_view",
                mapOf(
                    "screen_name" to "QPay Payment",
                    "screen_class" to "QPay Payment"
                )
            )
        }
        verify {
            analyticsTracker.trackEvent(
                "checkout_abandoned",
                mapOf(
                    "checkout_step" to "payment",
                    "value" to "88000",
                    "currency" to "MNT",
                    "items_count" to "3"
                )
            )
        }
    }

    @Test
    fun `finalize failure keeps session and retry can complete`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-retry",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-retry",
                invoice = invoice,
                amount = 246000L,
                itemCount = 1
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>()
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-retry") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "order-retry",
                status = "confirmed",
                paymentStatus = "paid",
                isPaid = true,
                invoiceId = "invoice-retry",
                paidAmount = 246000L,
                sessionState = "paid"
            )
        )
        coEvery { cartRepository.clearCart() } throws IllegalStateException("disk full") andThen Unit

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-retry", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.isPaid)
        assertNull(viewModel.uiState.value.completionResult)
        assertNotNull(checkoutSessionStore.pendingSession.value)

        coEvery { qpayDataSource.getCheckoutStatus("order-retry") } throws IllegalStateException("offline")
        viewModel.retryStatusCheck()
        advanceUntilIdle()
        assertEquals("disk full", viewModel.uiState.value.error)
        assertEquals(false, viewModel.uiState.value.isPolling)
        assertNull(viewModel.uiState.value.completionResult)

        viewModel.retryFinalizeOrder()
        advanceUntilIdle()

        val completion = viewModel.uiState.value.completionResult
        assertEquals("order-retry", completion?.orderId)
        assertEquals(
            PendingCheckoutSession.FINALIZATION_FINALIZED,
            checkoutSessionStore.pendingSession.value?.finalizationState
        )
        coVerify(exactly = 2) { cartRepository.clearCart() }
        verify {
            analyticsTracker.trackEvent(
                "order_finalize_failed",
                mapOf(
                    "transaction_id" to "order-retry",
                    "invoice_id" to "invoice-retry",
                    "item_count" to "1",
                    "value" to "246000",
                    "currency" to "MNT",
                    "delivery_option" to "delivery",
                    "reason_code" to "finalize_error",
                    "error_message" to "disk full"
                )
            )
        }
        verify {
            analyticsTracker.trackEvent(
                "order_finalize_retry",
                mapOf(
                    "transaction_id" to "order-retry",
                    "invoice_id" to "invoice-retry"
                )
            )
        }
    }

    @Test
    fun `on app resumed performs immediate check and finalizes paid order`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-resume",
            qrText = "qr"
        )

        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-resume",
                invoice = invoice,
                amount = 246000L
            )
        }

        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-resume") } returns emptyFlow()
        coEvery { qpayDataSource.getCheckoutStatus("order-resume") } returns
            QPayCheckoutStatus(
                orderId = "order-resume",
                status = "confirmed",
                paymentStatus = "paid",
                isPaid = true,
                invoiceId = "invoice-resume",
                paidAmount = 246000L,
                sessionState = "paid"
            )

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-resume", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        runCurrent()
        assertNull(viewModel.uiState.value.completionResult)

        viewModel.onAppResumed()
        advanceUntilIdle()

        assertEquals("order-resume", viewModel.uiState.value.completionResult?.orderId)
        coVerify(exactly = 1) { qpayDataSource.getCheckoutStatus("order-resume") }
    }

    @Test
    fun `offline at deadline stays retryable and recovers on resume`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-expired",
            qrText = "qr"
        )
        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-expired",
                invoice = invoice,
                amount = 246000L,
                createdAtMs = System.currentTimeMillis() - Constants.QPAY_TIMEOUT_MS - 1000L
            )
        }
        val qpayDataSource = mockk<QPayDataSource>(relaxed = true)
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        coEvery { qpayDataSource.getCheckoutStatus("order-expired") } throws IllegalStateException("offline")

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-expired", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertTrue(!viewModel.uiState.value.isClosed)
        assertTrue(viewModel.uiState.value.statusUnknown)
        assertEquals("order-expired", checkoutSessionStore.pendingSession.value?.orderId)
        coEvery { qpayDataSource.getCheckoutStatus("order-expired") } returns QPayCheckoutStatus(
            orderId = "order-expired", status = "confirmed", paymentStatus = "paid", isPaid = true,
            invoiceId = "invoice-expired", paidAmount = 246000L, sessionState = "paid"
        )
        viewModel.onAppResumed()
        advanceUntilIdle()
        assertEquals("order-expired", viewModel.uiState.value.completionResult?.orderId)
    }

    @Test
    fun `late payment on a cancelled order never clears the cart`() = runTest(dispatcher) {
        val store = CheckoutSessionStore().apply { setPendingSession("late", QPayInvoice("invoice", "qr"), 50000) }
        val source = mockk<QPayDataSource>()
        val cart = mockk<CartRepository>(relaxed = true)
        every { source.pollCheckoutStatus("late") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "late", status = "cancelled", paymentStatus = "paid", isPaid = true,
                invoiceId = "invoice", paidAmount = 50000L, sessionState = "paid"
            )
        )
        val viewModel = QPayPaymentViewModel(
            SavedStateHandle(mapOf("orderId" to "late")), source, cart, store, mockk(relaxed = true)
        )
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isClosed)
        assertEquals("Захиалга цуцлагдсан. Төлбөр буцаах хүсэлт үүслээ.", viewModel.uiState.value.error)
        assertNull(viewModel.uiState.value.completionResult)
        viewModel.cancel()
        assertNull(store.pendingSession.value)
        coVerify(exactly = 0) { source.cancelCheckout(any()) }
        coVerify(exactly = 0) { cart.clearCart() }
    }

    @Test
    fun `completed refund on a cancelled order reports the refund and never clears the cart`() = runTest(dispatcher) {
        val store = CheckoutSessionStore().apply { setPendingSession("refunded", QPayInvoice("invoice", "qr"), 50000) }
        val source = mockk<QPayDataSource>()
        val cart = mockk<CartRepository>(relaxed = true)
        every { source.pollCheckoutStatus("refunded") } returns flowOf(
            QPayCheckoutStatus(
                orderId = "refunded", status = "cancelled", paymentStatus = "refunded", isPaid = false,
                invoiceId = "invoice", paidAmount = 50000L, sessionState = "refunded"
            )
        )
        val viewModel = QPayPaymentViewModel(
            SavedStateHandle(mapOf("orderId" to "refunded")), source, cart, store, mockk(relaxed = true)
        )
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isClosed)
        assertEquals("Төлбөр буцаагдсан байна.", viewModel.uiState.value.error)
        assertNull(viewModel.uiState.value.completionResult)
        coVerify(exactly = 0) { cart.clearCart() }
    }

    @Test
    fun `cancel racing a successful payment verifies and completes the order`() = runTest(dispatcher) {
        val store = CheckoutSessionStore().apply { setPendingSession("paid", QPayInvoice("invoice", "qr"), 50000) }
        val source = mockk<QPayDataSource>()
        every { source.pollCheckoutStatus("paid") } returns emptyFlow()
        coEvery { source.cancelCheckout("paid") } throws OrderAlreadyPaidException()
        coEvery { source.getCheckoutStatus("paid") } returns QPayCheckoutStatus(
            orderId = "paid", status = "confirmed", paymentStatus = "paid", isPaid = true,
            invoiceId = "invoice", paidAmount = 50000L, sessionState = "paid"
        )
        val viewModel = QPayPaymentViewModel(
            SavedStateHandle(mapOf("orderId" to "paid")), source, mockk(relaxed = true), store, mockk(relaxed = true)
        )
        viewModel.cancel { error("must not dismiss as cancelled") }
        advanceUntilIdle()
        assertEquals("paid", viewModel.uiState.value.completionResult?.orderId)
    }

    @Test
    fun `aged session clears retry key only after confirmed terminal status`() = runTest(dispatcher) {
        for (paymentStatus in listOf("expired", "pending", null)) {
            val store = CheckoutSessionStore()
            val key = store.pendingRequestKey("aged-checkout")
            store.setPendingSession(
                "aged-order", QPayInvoice("aged-invoice", "qr"), 50000,
                createdAtMs = System.currentTimeMillis() - Constants.QPAY_TIMEOUT_MS - 1000,
                requestKey = key
            )
            val dataSource = mockk<QPayDataSource>()
            if (paymentStatus == null) {
                coEvery { dataSource.getCheckoutStatus("aged-order") } throws IllegalStateException("offline")
            } else {
                coEvery { dataSource.getCheckoutStatus("aged-order") } returns QPayCheckoutStatus(
                    orderId = "aged-order", status = "pending", paymentStatus = paymentStatus,
                    isPaid = false, invoiceId = "aged-invoice", paidAmount = null, sessionState = paymentStatus
                )
            }
            val viewModel = QPayPaymentViewModel(
                SavedStateHandle(mapOf("orderId" to "aged-order", "amount" to 50000L)),
                dataSource, mockk<CartRepository>(relaxed = true), store, mockk<AnalyticsTracker>(relaxed = true)
            )
            advanceUntilIdle()
            assertEquals(paymentStatus == "expired", viewModel.uiState.value.isClosed)
            assertEquals("aged-order", store.pendingSession.value?.orderId)
            if (paymentStatus == "expired") {
                assertNotEquals(key, store.pendingRequestKey("aged-checkout"))
            } else {
                assertEquals(key, store.pendingRequestKey("aged-checkout"))
            }
        }
    }

    @Test
    fun `status check failure surfaces retryable error on resume`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-status-error",
            qrText = "qr"
        )
        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-status-error",
                invoice = invoice,
                amount = 246000L
            )
        }
        val qpayDataSource = mockk<QPayDataSource>()
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        every { qpayDataSource.pollCheckoutStatus("order-status-error") } returns emptyFlow()
        coEvery { qpayDataSource.getCheckoutStatus("order-status-error") } throws IllegalStateException("boom")

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-status-error", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        runCurrent()
        viewModel.onAppResumed()
        runCurrent()

        assertTrue(viewModel.uiState.value.statusUnknown)
        assertTrue(!viewModel.uiState.value.isPolling)
        assertNull(viewModel.uiState.value.completionResult)
        viewModel.retryStatusCheck()
        runCurrent()
        assertTrue(viewModel.uiState.value.statusUnknown)
        assertTrue(!viewModel.uiState.value.isPolling)
        var left = false
        viewModel.cancel { left = true }
        runCurrent()
        assertTrue(left)
        coVerify(exactly = 0) { qpayDataSource.cancelCheckout(any()) }
        assertEquals("order-status-error", checkoutSessionStore.pendingSession.value?.orderId)
    }

    @Test
    fun `finalized persisted session resumes directly to completion and clears when consumed`() = runTest(dispatcher) {
        val invoice = QPayInvoice(
            invoiceId = "invoice-finalized",
            qrText = "qr"
        )
        val checkoutSessionStore = CheckoutSessionStore().apply {
            setPendingSession(
                orderId = "order-finalized",
                invoice = invoice,
                amount = 246000L,
                finalizationState = PendingCheckoutSession.FINALIZATION_FINALIZED,
                finalizedAtMs = System.currentTimeMillis()
            )
        }
        val qpayDataSource = mockk<QPayDataSource>(relaxed = true)
        val cartRepository = mockk<CartRepository>(relaxed = true)
        val analyticsTracker = mockk<AnalyticsTracker>(relaxed = true)

        val viewModel = QPayPaymentViewModel(
            savedStateHandle = SavedStateHandle(mapOf("orderId" to "order-finalized", "amount" to 246000L)),
            qpayDataSource = qpayDataSource,
            cartRepository = cartRepository,
            checkoutSessionStore = checkoutSessionStore,
            analyticsTracker = analyticsTracker
        )

        advanceUntilIdle()

        assertEquals("order-finalized", viewModel.uiState.value.completionResult?.orderId)
        viewModel.consumeCompletionResult()
        assertNull(checkoutSessionStore.pendingSession.value)
    }
}
