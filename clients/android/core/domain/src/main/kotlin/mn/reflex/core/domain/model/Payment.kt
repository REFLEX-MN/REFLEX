package mn.reflex.core.domain.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * QPay invoice model.
 * Matches iOS QPayInvoice structure.
 */
@Serializable
data class QPayInvoice(
    @SerialName("invoice_id")
    val invoiceId: String,
    @SerialName("qr_text")
    val qrText: String,
    @SerialName("qr_image")
    val qrImage: String? = null,
    @SerialName("urls")
    val deepLinks: List<QPayDeepLink> = emptyList(),
    @SerialName("invoice_description")
    val description: String? = null,
    @SerialName("invoice_receiver_code")
    val receiverCode: String? = null,
    @SerialName("sender_invoice_no")
    val senderInvoiceNo: String? = null,
    @SerialName("invoice_due_date")
    val dueDate: String? = null,
    @SerialName("amount")
    val amount: Long? = null
) {
    /**
     * Check if invoice has expired (15 minutes from creation)
     */
    val isExpired: Boolean
        get() {
            // QPay invoices typically expire after 15 minutes
            // This would need actual timestamp comparison in production
            return false
        }
}

/**
 * QPay deep link for bank apps.
 * Each bank has its own deep link for opening the payment in their app.
 */
@Serializable
data class QPayDeepLink(
    val name: String,
    val description: String? = null,
    val logo: String? = null,
    val link: String
) {
    companion object {
        /**
         * Names must match QPay response values.
         */
        val knownBanks = mapOf(
            "Khan bank" to "Khan Bank",
            "Golomt bank" to "Golomt Bank",
            "Golomt" to "Golomt Bank",
            "Trade and Development bank" to "TDB Bank",
            "TDB" to "TDB Bank",
            "State bank" to "State Bank",
            "State bank 2.0" to "State Bank",
            "State bank 3.0" to "State Bank",
            "Xac bank" to "XacBank",
            "XacBank" to "XacBank",
            "M bank" to "M Bank",
            "Bogd bank" to "Bogd Bank",
            "Capitron bank" to "Capitron Bank",
            "Chinggis khaan bank" to "CK Bank",
            "Most money" to "Most Money",
            "Most Money" to "Most Money",
            "Social Pay" to "Social Pay",
            "Pocket" to "Pocket",
            "Hipay" to "HiPay",
            "Hi-Pay" to "HiPay",
            "qPay wallet" to "QPay Wallet",
            "QPay wallet" to "QPay Wallet",
            "Monpay" to "MonPay",
            "National investment bank" to "NI Bank",
            "NI bank" to "NI Bank",
            "Trans bank" to "Trans Bank",
            "Ard App" to "Ard App",
            "Toki App" to "Toki",
            "Arig bank" to "Arig Bank",
            "Happy Pay" to "Happy Pay"
        )
    }
}

/**
 * QPay payment check response.
 */
@Serializable
data class QPayPaymentCheckResponse(
    @SerialName("count")
    val count: Int = 0,
    @SerialName("paid_amount")
    val paidAmount: Long = 0,
    @SerialName("rows")
    val rows: List<QPayPaymentRow> = emptyList()
) {
    /**
     * Check if payment is completed
     */
    val isPaid: Boolean
        get() = count > 0 && paidAmount > 0
}

@Serializable
data class QPayCheckoutItemRequest(
    val productId: String,
    val size: String,
    val quantity: Int,
    val color: String? = null
)

@Serializable
data class QPayCheckoutSession(
    val orderId: String,
    val subtotal: Long,
    val deliveryFee: Long,
    val total: Long,
    val invoice: QPayInvoice
)

@Serializable
data class QPayCheckoutStatus(
    val orderId: String,
    val status: String,
    val paymentStatus: String,
    val isPaid: Boolean,
    val invoiceId: String,
    val paidAmount: Long? = null,
    val sessionState: String
)

/**
 * Individual payment transaction row from QPay.
 */
@Serializable
data class QPayPaymentRow(
    @SerialName("payment_id")
    val paymentId: String,
    @SerialName("payment_status")
    val paymentStatus: String,
    @SerialName("payment_amount")
    val paymentAmount: Long,
    @SerialName("payment_currency")
    val paymentCurrency: String = "MNT",
    @SerialName("payment_wallet")
    val paymentWallet: String? = null,
    @SerialName("payment_date")
    val paymentDate: String? = null
)

/**
 * Create invoice request
 */
@Serializable
data class CreateInvoiceRequest(
    @SerialName("order_id")
    val orderId: String,
    @SerialName("amount")
    val amount: Long,
    @SerialName("description")
    val description: String
)

/**
 * Payment result states for UI
 */
sealed interface PaymentResult {
    data object Idle : PaymentResult
    data object Loading : PaymentResult
    data class Success(val invoice: QPayInvoice) : PaymentResult
    data class Paid(val paymentId: String) : PaymentResult
    data class Failed(val message: String) : PaymentResult
    data object Timeout : PaymentResult
    data object Cancelled : PaymentResult
}
