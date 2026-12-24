package mn.reflex.feature.checkout

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlin.math.max
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.common.Constants
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.data.session.PendingCheckoutSession
import mn.reflex.core.domain.model.ExternalLinkPolicy
import mn.reflex.core.domain.model.ExternalLinkValidationResult
import mn.reflex.core.domain.model.PaymentStatus
import mn.reflex.core.domain.model.QPayCheckoutStatus
import mn.reflex.core.domain.model.QPayDeepLink
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.network.qpay.OrderAlreadyPaidException
import mn.reflex.core.network.qpay.QPayDataSource
import javax.inject.Inject

data class QPayPaymentUiState(
    val invoice: QPayInvoice? = null,
    val amount: Long = 0,
    val deepLinks: List<QPayDeepLink> = emptyList(),
    val isPolling: Boolean = false,
    val isFinalizingOrder: Boolean = false,
    val isPaid: Boolean = false,
    val completionResult: CheckoutCompletionResult? = null,
    val remainingSeconds: Int = 300,
    val error: String? = null,
    val isClosed: Boolean = false,
    val statusUnknown: Boolean = false,
    val bankAppPrompt: QPayDeepLink? = null
)

@HiltViewModel
class QPayPaymentViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val qpayDataSource: QPayDataSource,
    private val cartRepository: CartRepository,
    private val checkoutSessionStore: CheckoutSessionStore,
    private val analyticsTracker: AnalyticsTracker
) : ViewModel() {

    private val orderId: String = savedStateHandle.get<String>("orderId") ?: ""
    private val amount: Long = savedStateHandle.get<Long>("amount") ?: 0L

    private val _uiState = MutableStateFlow(QPayPaymentUiState(amount = amount))
    val uiState = _uiState.asStateFlow()

    private var pollingJob: Job? = null
    private var timerJob: Job? = null
    private var foregroundCheckJob: Job? = null
    private var timeoutCheckJob: Job? = null
    private var hasTrackedScreen = false

    init {
        loadSessionData()
    }

    private fun loadSessionData() {
        val session = checkoutSessionStore.pendingSession.value
        if (session == null || session.orderId != orderId) {
            _uiState.update {
                it.copy(
                    error = "Төлбөрийн сесс олдсонгүй. Буцаж дахин оролдоно уу.",
                    isPolling = false
                )
            }
            analyticsTracker.trackEvent("payment_session_missing")
            return
        }
        if (session.finalizationState == PendingCheckoutSession.FINALIZATION_FINALIZED) {
            emitCompletion(session)
            return
        }
        if (isSessionExpired(session)) {
            onSessionTimedOut()
            return
        }

        _uiState.update {
            it.copy(
                invoice = session.invoice,
                amount = if (amount > 0) amount else session.amount,
                deepLinks = session.invoice.deepLinks,
                isPolling = true,
                error = null,
                remainingSeconds = remainingSecondsFor(session)
            )
        }

        startTimer(session)
        startPolling()
    }

    private fun startPolling() {
        pollingJob?.cancel()
        _uiState.update { it.copy(isPolling = true, error = null) }
        pollingJob = viewModelScope.launch {
            try {
                qpayDataSource.pollCheckoutStatus(orderId).collect { response ->
                    handleCheckoutStatus(response)
                }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                markStatusUnknown()
            }
        }
    }

    fun onAppResumed() {
        val state = _uiState.value
        if (state.isClosed || state.isFinalizingOrder || state.completionResult != null) return
        if (foregroundCheckJob?.isActive == true) return
        val session = checkoutSessionStore.pendingSession.value
        if (session == null || session.orderId != orderId) {
            _uiState.update {
                it.copy(
                    isPolling = false,
                    error = "Төлбөрийн сесс олдсонгүй. Буцаж дахин оролдоно уу."
                )
            }
            return
        }
        if (session.finalizationState == PendingCheckoutSession.FINALIZATION_FINALIZED) {
            emitCompletion(session)
            return
        }
        if (isSessionExpired(session)) {
            onSessionTimedOut()
            return
        }

        foregroundCheckJob = viewModelScope.launch {
            checkCheckoutStatus(restartPollingOnPending = true)
        }
    }

    fun trackScreen() {
        if (hasTrackedScreen) return
        hasTrackedScreen = true
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "QPay Payment",
                "screen_class" to "QPay Payment"
            )
        )
    }

    private suspend fun checkCheckoutStatus(restartPollingOnPending: Boolean) {
        try {
            val response = qpayDataSource.getCheckoutStatus(orderId)
            val handled = handleCheckoutStatus(response)
            if (!handled && !_uiState.value.isClosed) {
                val session = checkoutSessionStore.pendingSession.value
                if (!restartPollingOnPending || session == null || session.orderId != orderId ||
                    remainingSecondsFor(session) <= 0
                ) {
                    // A local deadline does not prove that the invoice expired.
                    markStatusUnknown()
                    return
                }
                // Cancel stops both jobs. A poll can also fail while the bank check is in flight.
                if (timerJob?.isActive != true) startTimer(session)
                if (pollingJob?.isActive != true) startPolling()
                else _uiState.update { it.copy(isPolling = true) }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            markStatusUnknown()
        }
    }

    private fun markStatusUnknown() {
        _uiState.update {
            if (it.isPaid || it.isClosed) it.copy(isPolling = false) else it.copy(
                statusUnknown = true,
                isPolling = false,
                error = null
            )
        }
        analyticsTracker.trackEvent("payment_failure", mapOf("reason_code" to "status_check_error"))
    }

    private fun handleCheckoutStatus(response: QPayCheckoutStatus): Boolean {
        // Late payments on cancelled orders go to refund handling, not fulfillment.
        if (response.isPaid && !response.status.equals("cancelled", ignoreCase = true)) {
            _uiState.update { it.copy(isPaid = true, isPolling = false, isClosed = false, statusUnknown = false, error = null) }
            timerJob?.cancel()
            pollingJob?.cancel()
            completePaidOrder()
            return true
        }

        val terminalFailure = terminalFailureFor(response)
        if (terminalFailure != null) {
            // A failed payment attempt does not close the invoice at the bank.
            val canRecheck = terminalFailure.reasonCode == "failed" && response.invoiceId.isNotBlank()
            if (!canRecheck) checkoutSessionStore.completePendingRequest(orderId)
            timerJob?.cancel()
            pollingJob?.cancel()
            val session = checkoutSessionStore.pendingSession.value
            _uiState.update {
                it.copy(
                    isClosed = !canRecheck, statusUnknown = false, isPolling = false,
                    isFinalizingOrder = false, isPaid = false, remainingSeconds = 0,
                    error = terminalFailure.message
                )
            }
            val identity = session?.orderIdentityParams().orEmpty()
            val expired = terminalFailure.reasonCode == "expired"
            analyticsTracker.trackEvent(
                "payment_failure",
                identity + ("reason_code" to if (expired) "timeout" else terminalFailure.reasonCode)
            )
            if (expired) analyticsTracker.trackEvent("payment_timeout", identity)
            return true
        }

        if (_uiState.value.isPaid) {
            _uiState.update { it.copy(isPolling = false) }
            return true
        }
        _uiState.update { it.copy(statusUnknown = false, error = null) }
        return false
    }

    private fun startTimer(session: PendingCheckoutSession) {
        timerJob?.cancel()
        timerJob = viewModelScope.launch {
            var remaining = remainingSecondsFor(session)
            if (remaining <= 0) {
                onSessionTimedOut()
                return@launch
            }
            while (remaining > 0) {
                _uiState.update { it.copy(remainingSeconds = remaining) }
                delay(1000)
                remaining--
            }
            onSessionTimedOut()
        }
    }

    private fun completePaidOrder() {
        if (_uiState.value.isFinalizingOrder || _uiState.value.completionResult != null) return

        viewModelScope.launch {
            _uiState.update { it.copy(isFinalizingOrder = true, isPolling = false, error = null) }

            val session = checkoutSessionStore.pendingSession.value
            if (session == null) {
                _uiState.update {
                    it.copy(
                        isFinalizingOrder = false,
                        error = "Захиалгын мэдээлэл олдсонгүй. Буцаж дахин оролдоно уу."
                    )
                }
                return@launch
            }
            if (session.finalizationState == PendingCheckoutSession.FINALIZATION_FINALIZED) {
                emitCompletion(session)
                return@launch
            }

            try {
                checkoutSessionStore.updateFinalizationState(PendingCheckoutSession.FINALIZATION_FINALIZING)
                analyticsTracker.trackEvent(
                    "order_finalize_started",
                    session.orderFinalizeParams()
                )
                if (session.clearCartOnSuccess) {
                    cartRepository.clearCart()
                }
                analyticsTracker.trackEvent("order_finalize_success", session.orderIdentityParams())
                analyticsTracker.trackEvent("payment_success", session.orderIdentityParams())
                analyticsTracker.trackEvent(
                    "purchase",
                    session.purchaseParams()
                )
                checkoutSessionStore.updateFinalizationState(
                    PendingCheckoutSession.FINALIZATION_FINALIZED,
                    finalizedAtMs = System.currentTimeMillis()
                )
                emitCompletion(checkoutSessionStore.pendingSession.value ?: session)
            } catch (e: Exception) {
                analyticsTracker.trackEvent(
                    "payment_failure",
                    session.orderIdentityParams() + mapOf("reason_code" to "finalize_error")
                )
                analyticsTracker.trackEvent(
                    "payment_finalize_error",
                    session.orderIdentityParams() + mapOf("reason_code" to "finalize_error")
                )
                analyticsTracker.trackEvent(
                    "order_finalize_failed",
                    session.orderFinalizeParams() + mapOf(
                        "reason_code" to "finalize_error",
                        "error_message" to (e.message ?: "finalize_error")
                    )
                )
                checkoutSessionStore.updateFinalizationState(PendingCheckoutSession.FINALIZATION_FAILED)
                _uiState.update {
                    it.copy(
                        isFinalizingOrder = false,
                        isPaid = true,
                        error = e.message ?: "Захиалга баталгаажуулахад алдаа гарлаа"
                    )
                }
            }
        }
    }

    fun retryStatusCheck() {
        foregroundCheckJob?.cancel()
        timeoutCheckJob?.cancel()
        foregroundCheckJob = viewModelScope.launch {
            // A recheck must not hide a paid order's outstanding cart error.
            _uiState.update { it.copy(isPolling = true, error = if (it.isPaid) it.error else null) }
            checkCheckoutStatus(restartPollingOnPending = true)
        }
    }

    fun retryFinalizeOrder() {
        val session = checkoutSessionStore.pendingSession.value
        analyticsTracker.trackEvent(
            "order_finalize_retry",
            session?.orderIdentityParams() ?: mapOf("reason_code" to "finalize_error")
        )
        completePaidOrder()
    }

    fun consumeCompletionResult() {
        if (checkoutSessionStore.pendingSession.value?.finalizationState ==
            PendingCheckoutSession.FINALIZATION_FINALIZED
        ) {
            checkoutSessionStore.clearPendingSession(orderId)
        }
        _uiState.update { it.copy(completionResult = null) }
    }

    fun openBankApp(context: Context, deepLink: QPayDeepLink) {
        when (val validation = ExternalLinkPolicy.validateBankLink(deepLink)) {
            is ExternalLinkValidationResult.Allowed -> {
                try {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(validation.uri)).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        validation.packageName?.let(::setPackage)
                    })
                } catch (_: Exception) {
                    _uiState.update { it.copy(error = null, bankAppPrompt = deepLink) }
                }
            }
            is ExternalLinkValidationResult.Rejected -> {
                _uiState.update { it.copy(error = "Банкны холбоос хүчингүй байна") }
            }
        }
    }

    fun openPlayStoreForBank(context: Context, deepLink: QPayDeepLink) {
        val query = Uri.encode(deepLink.name)
        val marketIntent = Intent(Intent.ACTION_VIEW, Uri.parse("market://search?q=$query&c=apps")).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://play.google.com/store/search?q=$query&c=apps")
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        try {
            context.startActivity(marketIntent)
        } catch (_: Exception) {
            try {
                context.startActivity(webIntent)
            } catch (_: Exception) {
                _uiState.update { it.copy(error = "Play Store нээхэд алдаа гарлаа.") }
            }
        }
    }

    fun consumeBankAppPrompt() {
        _uiState.update { it.copy(bankAppPrompt = null) }
    }

    fun clearError() {
        _uiState.update { it.copy(error = null) }
    }

    fun cancel(onCancelled: () -> Unit = {}) {
        // Leave the session intact until we can verify the bank's response.
        if (_uiState.value.statusUnknown) {
            onCancelled()
            return
        }
        if (_uiState.value.isClosed) {
            checkoutSessionStore.clearPendingSession(orderId)
            onCancelled()
            return
        }
        pollingJob?.cancel()
        timerJob?.cancel()
        foregroundCheckJob?.cancel()
        timeoutCheckJob?.cancel()
        viewModelScope.launch {
            try {
                qpayDataSource.cancelCheckout(orderId)
            } catch (_: OrderAlreadyPaidException) {
                _uiState.update { it.copy(isClosed = false, statusUnknown = true, isPolling = true) }
                checkCheckoutStatus(restartPollingOnPending = true)
                return@launch
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                markStatusUnknown()
                return@launch
            }

            val session = checkoutSessionStore.pendingSession.value
            if (session != null) {
                analyticsTracker.trackEvent(
                    "checkout_abandoned",
                    session.checkoutAbandonedParams("payment")
                )
            }
            analyticsTracker.trackEvent(
                "payment_failure",
                (session?.orderIdentityParams().orEmpty() + mapOf("reason_code" to "cancelled"))
            )
            analyticsTracker.trackEvent("payment_cancel", session?.orderIdentityParams().orEmpty())
            checkoutSessionStore.clearPendingSession(orderId)
            onCancelled()
        }
    }

    override fun onCleared() {
        pollingJob?.cancel()
        timerJob?.cancel()
        foregroundCheckJob?.cancel()
        timeoutCheckJob?.cancel()
    }

    private data class TerminalPaymentFailure(
        val reasonCode: String,
        val message: String
    )

    private fun terminalFailureFor(response: QPayCheckoutStatus): TerminalPaymentFailure? {
        return when {
            response.paymentStatus.equals("expired", ignoreCase = true) ->
                TerminalPaymentFailure(
                    reasonCode = "expired",
                    message = "Төлбөрийн хугацаа дууссан"
                )
            response.isPaid && response.status.equals("cancelled", ignoreCase = true) ->
                TerminalPaymentFailure(
                    reasonCode = "refund_pending",
                    message = "Захиалга цуцлагдсан. Төлбөр буцаах хүсэлт үүслээ."
                )
            response.paymentStatus.equals("refunded", ignoreCase = true) ->
                TerminalPaymentFailure(
                    reasonCode = "refunded",
                    message = "Төлбөр буцаагдсан байна."
                )
            response.status.equals("cancelled", ignoreCase = true) ->
                TerminalPaymentFailure(
                    reasonCode = "cancelled",
                    message = "Захиалга цуцлагдсан байна."
                )
            response.paymentStatus.equals("failed", ignoreCase = true) ->
                TerminalPaymentFailure(
                    reasonCode = "failed",
                    message = "Төлбөр амжилтгүй боллоо. Дахин оролдоно уу."
                )
            else -> null
        }
    }

    private fun emitCompletion(session: PendingCheckoutSession) {
        _uiState.update {
            it.copy(
                invoice = session.invoice,
                amount = if (amount > 0) amount else session.amount,
                deepLinks = session.invoice.deepLinks,
                isFinalizingOrder = false,
                isPaid = true,
                isPolling = false,
                error = null,
                completionResult = CheckoutCompletionResult(
                    orderId = session.orderId,
                    amount = if (amount > 0) amount else session.amount,
                    deliveryOption = session.deliveryOption,
                    paymentStatus = PaymentStatus.PAID
                )
            )
        }
    }

    private fun onSessionTimedOut() {
        if (timeoutCheckJob?.isActive == true || _uiState.value.isPaid) return
        pollingJob?.cancel()
        foregroundCheckJob?.cancel()
        _uiState.update { it.copy(remainingSeconds = 0, statusUnknown = true, isPolling = true) }
        timeoutCheckJob = viewModelScope.launch {
            checkCheckoutStatus(restartPollingOnPending = false)
        }
    }

    private fun isSessionExpired(session: PendingCheckoutSession): Boolean {
        return System.currentTimeMillis() - session.createdAtMs >= Constants.QPAY_TIMEOUT_MS
    }

    private fun remainingSecondsFor(session: PendingCheckoutSession): Int {
        val remainingMs = Constants.QPAY_TIMEOUT_MS - (System.currentTimeMillis() - session.createdAtMs)
        return max(0, (remainingMs / 1000L).toInt())
    }

    private fun PendingCheckoutSession.orderIdentityParams(): Map<String, String> =
        mapOf(
            "transaction_id" to orderId,
            "invoice_id" to invoice.invoiceId
        )

    private fun PendingCheckoutSession.orderFinalizeParams(): Map<String, String> =
        orderIdentityParams() + mapOf(
            "item_count" to itemCount.toString(),
            "value" to amount.toString(),
            "currency" to "MNT",
            "delivery_option" to deliveryOption
        )

    private fun PendingCheckoutSession.purchaseParams(): Map<String, String> =
        orderIdentityParams() + mapOf(
            "value" to amount.toString(),
            "currency" to "MNT",
            "items_count" to itemCount.toString()
        )

    private fun PendingCheckoutSession.checkoutAbandonedParams(step: String): Map<String, String> =
        mapOf(
            "checkout_step" to step,
            "value" to amount.toString(),
            "currency" to "MNT",
            "items_count" to itemCount.toString()
        )
}
