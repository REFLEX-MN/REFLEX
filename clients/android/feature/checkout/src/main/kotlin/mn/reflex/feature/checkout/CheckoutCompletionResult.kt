package mn.reflex.feature.checkout

import mn.reflex.core.domain.model.PaymentStatus

data class CheckoutCompletionResult(
    val orderId: String,
    val amount: Long,
    val deliveryOption: String,
    val paymentStatus: PaymentStatus
)
