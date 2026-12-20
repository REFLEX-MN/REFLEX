package mn.reflex.core.domain.model

/**
 * A back-in-stock alert for one product size, keyed by the backend product id.
 * ACTIVE alerts are armed (PDP chips); TRIGGERED alerts fired within the last
 * 14 days and drive the home "Ирлээ" card.
 */
enum class StockAlertStatus { ACTIVE, TRIGGERED }

data class StockAlert(
    val productId: String,
    val size: ProductSize,
    val status: StockAlertStatus = StockAlertStatus.ACTIVE,
    val triggeredAtMillis: Long? = null
)
